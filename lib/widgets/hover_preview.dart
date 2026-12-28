import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../i18n/strings.g.dart';
import '../media/media_item.dart';
import '../media/media_item_types.dart';
import '../media/media_server_client.dart';
import '../mpv/models.dart';
import '../mpv/player/player.dart';
import '../mpv/player/player_native.dart';
import '../mpv/video.dart';
import '../services/jellyfin_client.dart';
import '../theme/aurora.dart';
import '../theme/mono_tokens.dart';
import '../utils/app_logger.dart';
import '../media/catalog_item_ref.dart';
import '../utils/media_image_helper.dart';
import '../utils/media_navigation_helper.dart';
import '../utils/platform_detector.dart';
import '../utils/provider_extensions.dart';
import 'app_icon.dart';
import 'home_stage.dart';
import 'optimized_media_image.dart';

/// The card that grows out of a poster under the mouse and plays a piece of
/// the film. One at a time, desktop only.
abstract final class HoverPreview {
  static const _dwell = Duration(milliseconds: 550);

  static _PreviewHandle? _open;
  static bool _muted = true;

  static bool supports(BuildContext context, MediaItem item) =>
      PlatformDetector.usesTopNavigation(context) &&
      !item.isCatalogItem &&
      (item.isMovie || item.isShow || item.isSeason || item.isEpisode);

  /// Closes the open preview, if any.
  static void dismiss() => _open?.close();
}

class HoverPreviewRegion extends StatefulWidget {
  const HoverPreviewRegion({super.key, required this.item, required this.onOpen, required this.child});

  final MediaItem item;

  /// Opens the title, as a click on the card does.
  final VoidCallback onOpen;
  final Widget child;

  @override
  State<HoverPreviewRegion> createState() => _HoverPreviewRegionState();
}

class _HoverPreviewRegionState extends State<HoverPreviewRegion> {
  Timer? _dwell;
  _PreviewHandle? _handle;

  @override
  void dispose() {
    _dwell?.cancel();
    _handle?.close(immediately: true);
    super.dispose();
  }

  void _show() {
    if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
    final overlay = Overlay.of(context);
    final box = context.findRenderObject();
    final overlayBox = overlay.context.findRenderObject();
    if (box is! RenderBox || overlayBox is! RenderBox || !box.hasSize) return;
    final card = box.localToGlobal(Offset.zero, ancestor: overlayBox) & box.size;
    HoverPreview.dismiss();
    _handle = _PreviewHandle(
      overlay: overlay,
      item: widget.item,
      client: context.getMediaClientForItemOrNull(widget.item),
      card: card,
      bounds: overlayBox.size,
      onOpen: widget.onOpen,
      theme: InheritedTheme.capture(from: context, to: overlay.context),
      onClosed: () => _handle = null,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => _dwell?.cancel(),
      child: MouseRegion(
        onEnter: (event) {
          // A held button is a drag or a click in progress, not a look.
          if (event.buttons != 0) return;
          _dwell?.cancel();
          _dwell = Timer(HoverPreview._dwell, _show);
        },
        onExit: (_) {
          _dwell?.cancel();
          _handle?.scheduleCloseUnlessEntered();
        },
        child: widget.child,
      ),
    );
  }
}

class _PreviewHandle {
  _PreviewHandle({
    required this.overlay,
    required this.item,
    required this.client,
    required this.card,
    required this.bounds,
    required this.onOpen,
    required this.theme,
    required this.onClosed,
  }) {
    HoverPreview._open = this;
    entry = OverlayEntry(
      builder: (_) => theme.wrap(_PreviewCard(key: _key, handle: this)),
    );
    overlay.insert(entry);
  }

  final OverlayState overlay;
  final MediaItem item;
  final MediaServerClient? client;
  final Rect card;
  final Size bounds;
  final VoidCallback onOpen;
  final CapturedThemes theme;
  final VoidCallback onClosed;
  late final OverlayEntry entry;
  final GlobalKey<_PreviewCardState> _key = GlobalKey();
  bool entered = false;
  bool _closed = false;

  /// The card opened over the poster, so the mouse leaves one for the other.
  void scheduleCloseUnlessEntered() {
    Timer(const Duration(milliseconds: 90), () {
      if (!entered) close();
    });
  }

  void close({bool immediately = false}) {
    if (_closed) return;
    _closed = true;
    if (HoverPreview._open == this) HoverPreview._open = null;
    onClosed();
    final card = _key.currentState;
    if (immediately || card == null) {
      // May run while the tree is being torn down.
      WidgetsBinding.instance.addPostFrameCallback((_) => _remove());
      return;
    }
    unawaited(card.playExit().whenComplete(_remove));
  }

  void _remove() {
    if (entry.mounted) entry.remove();
    entry.dispose();
  }
}

class _PreviewCard extends StatefulWidget {
  const _PreviewCard({super.key, required this.handle});

  final _PreviewHandle handle;

  @override
  State<_PreviewCard> createState() => _PreviewCardState();
}

class _PreviewCardState extends State<_PreviewCard> with SingleTickerProviderStateMixin {
  late final AnimationController _entrance = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 340),
    reverseDuration: const Duration(milliseconds: 160),
  );
  late final CurvedAnimation _curve = CurvedAnimation(
    parent: _entrance,
    curve: Easing.emphasizedDecelerate,
    reverseCurve: Curves.easeIn,
  );
  late final _PreviewPlayback _playback = _PreviewPlayback(widget.handle.item, widget.handle.client);

  MediaItem get _item => widget.handle.item;

  @override
  void initState() {
    super.initState();
    // The picture sits in the window at fixed coordinates, so it starts once
    // the card has stopped growing.
    unawaited(
      _entrance.forward().then((_) {
        if (mounted) unawaited(_playback.start());
      }),
    );
    GestureBinding.instance.pointerRouter.addGlobalRoute(_handlePointer);
  }

  @override
  void dispose() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_handlePointer);
    unawaited(_playback.stop());
    _playback.dispose();
    _curve.dispose();
    _entrance.dispose();
    super.dispose();
  }

  void _handlePointer(PointerEvent event) {
    if (event is PointerScrollEvent || event is PointerPanZoomStartEvent) widget.handle.close();
  }

  Future<void> playExit() async {
    unawaited(_playback.stop());
    try {
      await _entrance.reverse().orCancel;
    } on TickerCanceled {
      // Disposed mid-exit; the entry goes either way.
    }
  }

  void _run(VoidCallback action) {
    widget.handle.close();
    action();
  }

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final card = widget.handle.card;
    final bounds = widget.handle.bounds;
    final width = math.min<double>(math.max<double>(card.width * 1.28, 380), bounds.width - 32);
    final mediaHeight = width * 9 / 16;
    const infoHeight = 142.0;
    final height = mediaHeight + infoHeight;
    final left = (card.center.dx - width / 2).clamp(16.0, math.max(16.0, bounds.width - width - 16)).toDouble();
    final top = (card.center.dy - height / 2).clamp(76.0, math.max(76.0, bounds.height - height - 16)).toDouble();
    final art = _item.heroArtCandidates(containerAspectRatio: 16 / 9);
    final radius = BorderRadius.circular(18);

    return Stack(
      children: [
        Positioned(
          left: left,
          top: top,
          width: width,
          height: height,
          child: AnimatedBuilder(
            animation: _curve,
            builder: (context, child) => Opacity(
              opacity: _curve.value.clamp(0.0, 1.0),
              child: Transform.scale(
                scale: 0.78 + 0.22 * _curve.value,
                // Grows out of the poster rather than out of its own middle.
                alignment: Alignment(
                  ((card.center.dx - left) / width * 2 - 1).clamp(-1.0, 1.0),
                  ((card.center.dy - top) / height * 2 - 1).clamp(-1.0, 1.0),
                ),
                child: child,
              ),
            ),
            child: MouseRegion(
              onEnter: (_) => widget.handle.entered = true,
              onExit: (_) => widget.handle.close(),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: radius,
                  boxShadow: [
                    BoxShadow(color: Colors.black.withValues(alpha: 0.6), blurRadius: 40, offset: const Offset(0, 18)),
                    BoxShadow(color: tk.auroraColors[1].withValues(alpha: 0.30), blurRadius: 50),
                  ],
                ),
                child: Material(
                  type: MaterialType.transparency,
                  child: Column(
                    children: [
                      GestureDetector(
                        onTap: () => _run(widget.handle.onOpen),
                        child: MouseRegion(
                          cursor: SystemMouseCursors.click,
                          child: SizedBox(
                            height: mediaHeight,
                            width: width,
                            child: ClipRRect(
                              borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
                              child: _buildPicture(art, width, mediaHeight),
                            ),
                          ),
                        ),
                      ),
                      Expanded(child: _buildInfo(tk)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPicture(List<String> art, double width, double height) {
    final tk = tokens(context);
    return ListenableBuilder(
      listenable: _playback,
      builder: (context, _) {
        final player = _playback.player;
        return Stack(
          fit: StackFit.expand,
          children: [
            OptimizedMediaImage(
              client: widget.handle.client,
              imagePath: art.firstOrNull ?? _item.thumbPath,
              width: width,
              height: height,
              imageType: ImageType.art,
            ),
            if (player != null) ...[
              Video(player: player, hasFirstFrame: _playback.hasPicture, backgroundColor: Colors.transparent),
              if (_playback.hasPicture.value) const _VideoWindow(),
            ],
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [tk.surface.withValues(alpha: 0), tk.surface.withValues(alpha: 0.85)],
                  stops: const [0.55, 1],
                ),
              ),
            ),
            if (_playback.hasPicture.value)
              Positioned(
                right: 12,
                bottom: 12,
                child: GlassButton(
                  size: 36,
                  round: true,
                  tooltip: t.common.mute,
                  onPressed: () => unawaited(_playback.toggleMuted()),
                  child: AppIcon(_playback.muted ? Symbols.volume_off_rounded : Symbols.volume_up_rounded, fill: 1),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildInfo(MonoTokens tk) {
    final title = _item.grandparentTitle ?? _item.displayTitle;
    final episode = _item.isEpisode && _item.parentIndex != null && _item.index != null
        ? 'S${_item.parentIndex} E${_item.index} · '
        : '';
    final progress = _item.hasActiveProgress ? _item.viewOffsetMs! / _item.durationMs! : null;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(18)),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [tk.surface, Color.lerp(tk.surface, tk.auroraColors[2], 0.22)!],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 8, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (progress != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 10, right: 4),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: SizedBox(
                    height: 4,
                    child: ColoredBox(
                      color: tk.text.withValues(alpha: 0.18),
                      child: FractionallySizedBox(
                        alignment: Alignment.centerLeft,
                        widthFactor: progress.clamp(0.0, 1.0),
                        child: DecoratedBox(decoration: BoxDecoration(gradient: tk.auroraLine)),
                      ),
                    ),
                  ),
                ),
              ),
            Expanded(
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '$episode$title',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: tk.text,
                            fontSize: 18,
                            height: 1.2,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.3,
                          ),
                        ),
                        const SizedBox(height: 8),
                        // One line: whatever does not fit is left off.
                        ClipRect(
                          child: SizedBox(height: 22, child: MediaFacts(item: _item, fontSize: 13, maxGenres: 1)),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  AuroraButton(
                    height: 46,
                    onPressed: () => _run(
                      () => unawaited(navigateToMediaItem(widget.handle.overlay.context, _item, playDirectly: true)),
                    ),
                    child: AppIcon(Symbols.play_arrow_rounded, fill: 1, size: 26, semanticLabel: t.common.play),
                  ),
                  const SizedBox(width: 8),
                  GlassButton(
                    size: 46,
                    round: true,
                    tooltip: t.cinema.moreInfo,
                    onPressed: () => _run(() => unawaited(navigateToMediaItem(widget.handle.overlay.context, _item))),
                    child: const AppIcon(Symbols.info_rounded),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens a hole in the interface: mpv draws in the window behind it.
class _VideoWindow extends LeafRenderObjectWidget {
  const _VideoWindow();

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderVideoWindow();
}

class _RenderVideoWindow extends RenderBox {
  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  void paint(PaintingContext context, Offset offset) {
    context.setWillChangeHint();
    context.canvas.drawRect(offset & size, Paint()..blendMode = BlendMode.clear);
  }
}

/// One muted mpv player for one preview.
class _PreviewPlayback extends ChangeNotifier {
  _PreviewPlayback(this._item, this._client);

  /// Ends of the previews before this one; the native player is a single slot.
  static Future<void> _previous = Future.value();
  static _PreviewPlayback? _current;

  /// How long to wait for a picture before leaving the still up for good.
  static const _patience = Duration(seconds: 8);

  final MediaItem _item;
  final MediaServerClient? _client;
  final ValueNotifier<bool> hasPicture = ValueNotifier(false);
  Player? player;
  StreamSubscription<void>? _firstPicture;
  StreamSubscription<bool>? _finished;
  Timer? _timeout;
  Future<void>? _stopping;
  bool _disposed = false;

  bool get muted => HoverPreview._muted;

  static Future<void> _yieldTo(PlayerNative newcomer) async {
    final current = _current;
    if (identical(current?.player, newcomer)) return;
    await current?.stop();
    await _previous;
  }

  Future<void> start() async {
    final client = _client;
    if (client is! JellyfinClient) return;
    PlayerNative.beforeVideoCore = _yieldTo;
    await _previous;
    if (_stopping != null) return;
    _current = this;
    try {
      final source = await client.resolvePreviewStream(_item);
      if (source == null || _stopping != null) return;
      final player = this.player = Player();
      _firstPicture = player.streams.playbackRestart.listen((_) {
        if (_stopping != null || hasPicture.value) return;
        _timeout?.cancel();
        // The decoder is ready a little before its first picture is on screen.
        _timeout = Timer(const Duration(milliseconds: 250), () {
          if (_stopping != null) return;
          hasPicture.value = true;
          notifyListeners();
        });
      });
      _finished = player.streams.completed.listen((completed) {
        if (completed) unawaited(stop());
      });
      _timeout = Timer(_patience, () => unawaited(stop()));
      // Small buffers: a glance at a poster should not pull down a film.
      for (final MapEntry(:key, :value) in {
        'hwdec': 'auto-safe',
        'mute': muted ? 'yes' : 'no',
        'sid': 'no',
        'panscan': '1.0',
        'demuxer-max-bytes': '24MiB',
        'demuxer-max-back-bytes': '1MiB',
        'demuxer-readahead-secs': '6',
      }.entries) {
        await player.setProperty(key, value);
        if (_stopping != null) return;
      }
      notifyListeners();
      await player.open(Media(source.url, start: source.start));
    } catch (error, stackTrace) {
      appLogger.d('Hover preview unavailable', error: error, stackTrace: stackTrace);
      await stop();
    }
  }

  Future<void> toggleMuted() async {
    HoverPreview._muted = !HoverPreview._muted;
    notifyListeners();
    await player?.setProperty('mute', muted ? 'yes' : 'no');
  }

  Future<void> stop() => _stopping ??= _stop();

  Future<void> _stop() async {
    _timeout?.cancel();
    final player = this.player;
    this.player = null;
    hasPicture.value = false;
    if (!_disposed) notifyListeners();
    if (identical(_current, this)) _current = null;
    unawaited(_firstPicture?.cancel());
    unawaited(_finished?.cancel());
    if (player == null) return;
    final done = player.dispose().catchError((Object error) {
      appLogger.w('Hover preview player did not close cleanly', error: error);
    });
    _previous = done;
    await done;
  }

  @override
  void dispose() {
    _disposed = true;
    hasPicture.dispose();
    super.dispose();
  }
}
