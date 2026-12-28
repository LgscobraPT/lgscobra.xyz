import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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
  /// How long the mouse rests on a poster before its card opens.
  static const _dwell = Duration(milliseconds: 320);

  /// The same for someone going from one card to the next.
  static const _nextDwell = Duration(milliseconds: 140);
  static const _streak = Duration(milliseconds: 900);

  /// A mouse passing over a poster stays shorter than this. From here on the
  /// card is likely enough to fetch what it needs.
  static const _glance = Duration(milliseconds: 90);

  static _PreviewHandle? _open;
  static final Stopwatch _sinceClosed = Stopwatch();
  static bool _muted = true;

  static bool supports(BuildContext context, MediaItem item) =>
      PlatformDetector.usesTopNavigation(context) &&
      !item.isCatalogItem &&
      (item.isMovie || item.isShow || item.isSeason || item.isEpisode);

  /// Closes the open preview, if any.
  static void dismiss() => _open?.close();

  /// Where the mouse was when the page last scrolled. Posters pass under it
  /// then, and no card opens until it has moved on from there.
  static Offset? _scrolledAt;
  static const _nudge = 6.0;

  static bool _restsAfterScroll(Offset position) {
    final scrolledAt = _scrolledAt;
    if (scrolledAt == null) return false;
    if ((position - scrolledAt).distance <= _nudge) return true;
    _scrolledAt = null;
    return false;
  }

  /// The region under the mouse, and how many there are.
  static _HoverPreviewRegionState? _hovered;
  static int _regions = 0;

  static void _addRegion() {
    if (_regions++ == 0) GestureBinding.instance.pointerRouter.addGlobalRoute(_watchScroll);
  }

  static void _removeRegion() {
    if (--_regions > 0) return;
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_watchScroll);
    _scrolledAt = null;
  }

  /// Scrolling is for the page, so an open card makes way for it.
  static void _watchScroll(PointerEvent event) {
    if (event is! PointerScrollEvent && event is! PointerPanZoomStartEvent) return;
    _scrolledAt = event.position;
    _hovered?._cancel();
    final open = _open;
    if (open == null) return;
    final tookIt = open.covers(event.position);
    open.close();
    if (tookIt) _passOn(event);
  }

  /// Gives [event], which the closed card received, to what lies under it.
  static void _passOn(PointerEvent event) {
    final below = HitTestResult();
    GestureBinding.instance.hitTestInView(below, event.position, event.viewId);
    for (final entry in below.path) {
      // The binding itself is still busy with this event, and completes it.
      if (entry.target == GestureBinding.instance) continue;
      entry.target.handleEvent(event.transformed(entry.transform), entry);
    }
  }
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
  Timer? _glance;
  Timer? _dwell;
  _PreviewHandle? _handle;

  @override
  void initState() {
    super.initState();
    HoverPreview._addRegion();
  }

  @override
  void dispose() {
    _cancel();
    _handle?.close(immediately: true);
    if (HoverPreview._hovered == this) HoverPreview._hovered = null;
    HoverPreview._removeRegion();
    super.dispose();
  }

  /// Opens the card once the mouse has rested here for [dwell].
  void _await(Duration dwell) {
    _cancel();
    _glance = Timer(HoverPreview._glance, _prepare);
    _dwell = Timer(dwell, _show);
  }

  void _cancel() {
    _glance?.cancel();
    _dwell?.cancel();
  }

  /// The poster and the space around it, or null where no card may open.
  ({OverlayState overlay, Rect card, Size bounds})? _place() {
    if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return null;
    final overlay = Overlay.of(context);
    final box = context.findRenderObject();
    final overlayBox = overlay.context.findRenderObject();
    if (box is! RenderBox || overlayBox is! RenderBox || !box.hasSize) return null;
    final card = box.localToGlobal(Offset.zero, ancestor: overlayBox) & box.size;
    return (overlay: overlay, card: card, bounds: overlayBox.size);
  }

  void _prepare() {
    final place = _place();
    if (place == null) return;
    final client = context.getMediaClientForItemOrNull(widget.item);
    final layout = _PreviewLayout(place.card, place.bounds);
    unawaited(
      OptimizedMediaImage.precache(
        context,
        client: client,
        imagePath: _previewArt(widget.item),
        width: layout.width,
        height: layout.mediaHeight,
        imageType: ImageType.art,
      ),
    );
    _PreviewPlayback.prepare(widget.item, client);
  }

  void _show() {
    final place = _place();
    if (place == null) return;
    HoverPreview.dismiss();
    _handle = _PreviewHandle(
      overlay: place.overlay,
      item: widget.item,
      client: context.getMediaClientForItemOrNull(widget.item),
      card: place.card,
      bounds: place.bounds,
      onOpen: widget.onOpen,
      theme: InheritedTheme.capture(from: context, to: place.overlay.context),
      onClosed: () => _handle = null,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => _cancel(),
      child: MouseRegion(
        onEnter: (event) {
          // A held button is a drag or a click in progress, not a look.
          if (event.buttons != 0) return;
          HoverPreview._hovered = this;
          _cancel();
          if (HoverPreview._restsAfterScroll(event.position)) return;
          final closed = HoverPreview._sinceClosed;
          final onAStreak = closed.isRunning && closed.elapsed < HoverPreview._streak;
          _await(onAStreak ? HoverPreview._nextDwell : HoverPreview._dwell);
        },
        onHover: (event) {
          if (HoverPreview._scrolledAt == null || HoverPreview._restsAfterScroll(event.position)) return;
          _await(HoverPreview._dwell);
        },
        onExit: (_) {
          if (HoverPreview._hovered == this) HoverPreview._hovered = null;
          _cancel();
          _handle?.scheduleCloseUnlessEntered();
        },
        child: widget.child,
      ),
    );
  }
}

String? _previewArt(MediaItem item) =>
    item.heroArtCandidates(containerAspectRatio: 16 / 9).firstOrNull ?? item.thumbPath;

/// Where the card stands: over its poster, as far as the window allows.
class _PreviewLayout {
  _PreviewLayout(this.card, Size bounds)
    : width = math.min<double>(math.max<double>(card.width * 1.28, 380), bounds.width - 32),
      _bounds = bounds;

  static const double _infoHeight = 142;

  final Rect card;
  final Size _bounds;
  final double width;

  double get mediaHeight => width * 9 / 16;
  double get height => mediaHeight + _infoHeight;
  double get left => (card.center.dx - width / 2).clamp(16.0, math.max(16.0, _bounds.width - width - 16)).toDouble();
  double get top => (card.center.dy - height / 2).clamp(76.0, math.max(76.0, _bounds.height - height - 16)).toDouble();

  /// The poster's middle within the card, which grows out of it.
  Alignment get origin => Alignment(
    ((card.center.dx - left) / width * 2 - 1).clamp(-1.0, 1.0),
    ((card.center.dy - top) / height * 2 - 1).clamp(-1.0, 1.0),
  );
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
  final GlobalKey _surface = GlobalKey();
  bool entered = false;
  bool _closed = false;

  bool get isClosed => _closed;

  bool covers(Offset position) {
    final box = _surface.currentContext?.findRenderObject();
    return box is RenderBox && box.hasSize && box.size.contains(box.globalToLocal(position));
  }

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
    HoverPreview._sinceClosed
      ..reset()
      ..start();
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
    entry
      ..remove()
      ..dispose();
  }
}

class _PreviewCard extends StatefulWidget {
  const _PreviewCard({super.key, required this.handle});

  final _PreviewHandle handle;

  @override
  State<_PreviewCard> createState() => _PreviewCardState();
}

class _PreviewCardState extends State<_PreviewCard> with TickerProviderStateMixin {
  late final AnimationController _entrance = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
    reverseDuration: const Duration(milliseconds: 130),
  );
  late final CurvedAnimation _curve = CurvedAnimation(
    parent: _entrance,
    curve: Easing.emphasizedDecelerate,
    reverseCurve: Curves.easeIn,
  );
  late final Animation<double> _scale = Tween<double>(begin: 0.8, end: 1).animate(_curve);

  /// The still over the moving picture, which it gives way to.
  late final AnimationController _still = AnimationController(
    vsync: this,
    value: 1,
    duration: const Duration(milliseconds: 320),
  );
  late final Animation<double> _stillOpacity = _still.drive(CurveTween(curve: Curves.easeOut));
  late final _PreviewLayout _layout = _PreviewLayout(widget.handle.card, widget.handle.bounds);
  late final _PreviewPlayback _playback = _PreviewPlayback(widget.handle.item, widget.handle.client);

  /// The picture sits in the window at fixed coordinates, so it is only shown
  /// once the card has stopped growing.
  bool _settled = false;

  MediaItem get _item => widget.handle.item;

  @override
  void initState() {
    super.initState();
    unawaited(
      _entrance.forward().then((_) {
        if (!mounted) return;
        setState(() => _settled = true);
        _syncStill();
      }),
    );
    _playback.addListener(_syncStill);
    unawaited(_playback.start());
  }

  @override
  void dispose() {
    _playback.removeListener(_syncStill);
    unawaited(_playback.stop());
    _playback.dispose();
    _still.dispose();
    _curve.dispose();
    _entrance.dispose();
    super.dispose();
  }

  void _syncStill() {
    if (_settled && _playback.hasPicture.value) {
      unawaited(_still.reverse());
    } else {
      _still.value = 1;
    }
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
    final width = _layout.width;
    final mediaHeight = _layout.mediaHeight;
    final radius = BorderRadius.circular(18);

    return Stack(
      children: [
        Positioned(
          left: _layout.left,
          top: _layout.top,
          width: width,
          height: _layout.height,
          // The card is painted once; growing and fading only move the result.
          child: _PreviewEntrance(
            opacity: _curve,
            scale: _scale,
            origin: _layout.origin,
            child: _TouchableWhileOpen(
              key: widget.handle._surface,
              handle: widget.handle,
              child: MouseRegion(
                onEnter: (_) => widget.handle.entered = true,
                onExit: (_) => widget.handle.close(),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: radius,
                    boxShadow: [
                      BoxShadow(
                        color: Color.lerp(Colors.black, tk.auroraColors[1], 0.35)!.withValues(alpha: 0.6),
                        blurRadius: 28,
                        offset: const Offset(0, 12),
                      ),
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
                                child: _buildPicture(width, mediaHeight),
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
        ),
      ],
    );
  }

  Widget _buildPicture(double width, double height) {
    final tk = tokens(context);
    return ListenableBuilder(
      listenable: _playback,
      builder: (context, _) {
        final player = _settled ? _playback.player : null;
        return Stack(
          fit: StackFit.expand,
          children: [
            if (player != null) ...[
              Video(player: player, hasFirstFrame: _playback.hasPicture, backgroundColor: Colors.transparent),
              if (_playback.hasPicture.value) const _VideoWindow(),
            ],
            FadeTransition(
              opacity: _stillOpacity,
              child: OptimizedMediaImage(
                client: widget.handle.client,
                imagePath: _previewArt(_item),
                width: width,
                height: height,
                imageType: ImageType.art,
              ),
            ),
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

/// Lets the mouse through from the moment the card closes, while it still
/// shrinks away.
class _TouchableWhileOpen extends SingleChildRenderObjectWidget {
  const _TouchableWhileOpen({super.key, required this.handle, required super.child});

  final _PreviewHandle handle;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderTouchableWhileOpen(handle);
}

class _RenderTouchableWhileOpen extends RenderProxyBox {
  _RenderTouchableWhileOpen(this.handle);

  /// One card, one handle: it never changes.
  final _PreviewHandle handle;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) =>
      !handle.isClosed && super.hitTest(result, position: position);
}

/// Grows [child] out of [origin] while it fades in.
class _PreviewEntrance extends StatelessWidget {
  const _PreviewEntrance({required this.opacity, required this.scale, required this.origin, required this.child});

  final Animation<double> opacity;
  final Animation<double> scale;
  final Alignment origin;
  final Widget child;

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: opacity,
    child: ScaleTransition(
      scale: scale,
      alignment: origin,
      child: RepaintBoundary(child: child),
    ),
  );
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

/// What each title plays, asked for once and kept while people browse.
abstract final class _PreviewSources {
  static const _limit = 60;
  static final Map<String, Future<({String url, Duration start})?>> _known = {};

  static Future<({String url, Duration start})?> of(MediaItem item, JellyfinClient client) {
    // Where to start moves along with what has been watched.
    final key = '${item.globalKey}@${item.viewOffsetMs}';
    final known = _known.remove(key);
    if (known != null) return _known[key] = known;
    if (_known.length >= _limit) _known.remove(_known.keys.first);
    final source = client.resolvePreviewStream(item);
    source.then<void>((_) {}, onError: (Object _) => _known.remove(key));
    return _known[key] = source;
  }
}

/// The mpv player behind the previews.
///
/// Starting one takes longer than anything else about a preview, so it starts
/// while the mouse is still resting on the poster and stays for the next one.
abstract final class _PreviewEngine {
  static const _idle = Duration(seconds: 45);

  static Player? _player;
  static Future<Player>? _ready;
  static Future<void> _closing = Future.value();
  static Timer? _retirement;

  static Future<Player> acquire() {
    _retirement?.cancel();
    return _ready ??= _start();
  }

  /// Gives the player back; it goes if nobody asks for it again soon.
  static void release() {
    _retirement?.cancel();
    if (_ready != null) _retirement = Timer(_idle, () => unawaited(close()));
  }

  static bool owns(PlayerNative player) => identical(player, _player);

  static Future<Player> _start() async {
    await _closing;
    PlayerNative.beforeVideoCore = _PreviewPlayback._yieldTo;
    final player = _player = Player();
    try {
      await player.setProperty('hwdec', 'auto-safe');
    } catch (_) {
      _ready = null;
      _player = null;
      _closing = _dispose(player);
      rethrow;
    }
    await Future.wait([
      for (final MapEntry(:key, :value) in const {
        'sid': 'no',
        'panscan': '1.0',
        // The nearest key frame will do, and it is there much sooner.
        'hr-seek': 'no',
        // A small picture needs none of the film's own finesse.
        'scale': 'bilinear',
        'cscale': 'bilinear',
        'dscale': 'bilinear',
        'deband': 'no',
        'vd-lavc-fast': 'yes',
        'vd-lavc-skiploopfilter': 'nonref',
        'demuxer-lavf-analyzeduration': '1',
        // Small buffers: a glance at a poster should not pull down a film.
        'demuxer-max-bytes': '24MiB',
        'demuxer-max-back-bytes': '1MiB',
        'demuxer-readahead-secs': '6',
      }.entries)
        player.setProperty(key, value).catchError((Object error) {
          appLogger.d('Hover preview: $key not applied', error: error);
        }),
    ]);
    return player;
  }

  static Future<void> close() {
    _retirement?.cancel();
    final ready = _ready;
    if (ready == null) return _closing;
    _ready = null;
    return _closing = ready.then<void>((player) {
      if (identical(_player, player)) _player = null;
      return _dispose(player);
    }, onError: (Object _) {});
  }

  static Future<void> _dispose(Player player) => player.dispose().catchError((Object error) {
    appLogger.w('Hover preview player did not close cleanly', error: error);
  });
}

/// One preview's turn at the shared player.
class _PreviewPlayback extends ChangeNotifier {
  _PreviewPlayback(this._item, this._client);

  /// Ends of the previews before this one.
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

  /// Fetches what a preview of [item] needs before anyone asks to see it.
  static void prepare(MediaItem item, MediaServerClient? client) {
    if (client is! JellyfinClient) return;
    unawaited(_PreviewSources.of(item, client).then<void>((_) {}, onError: (Object _) {}));
    unawaited(_PreviewEngine.acquire().then<void>((_) {}, onError: (Object _) {}));
    if (_current == null) _PreviewEngine.release();
  }

  /// The native side holds one video player: a film takes it from here.
  static Future<void> _yieldTo(PlayerNative newcomer) async {
    if (_PreviewEngine.owns(newcomer)) return;
    await _current?.stop();
    await _previous;
    await _PreviewEngine.close();
  }

  Future<void> start() async {
    final client = _client;
    if (client is! JellyfinClient) return;
    await _previous;
    if (_stopping != null) return;
    _current = this;
    try {
      final engine = _PreviewEngine.acquire();
      final source = await _PreviewSources.of(_item, client);
      final player = await engine;
      if (_stopping != null) return;
      if (source == null) return await stop();
      this.player = player;
      _firstPicture = player.streams.playbackRestart.listen((_) {
        if (_stopping != null || hasPicture.value) return;
        _timeout?.cancel();
        // The decoder is ready a little before its first picture is on screen.
        _timeout = Timer(const Duration(milliseconds: 80), () {
          if (_stopping != null) return;
          hasPicture.value = true;
          notifyListeners();
        });
      });
      _finished = player.streams.completed.listen((completed) {
        if (completed) unawaited(stop());
      });
      _timeout = Timer(_patience, () => unawaited(stop()));
      await _applySound(player);
      if (_stopping != null) return;
      notifyListeners();
      await player.open(Media(source.url, start: source.start));
    } catch (error, stackTrace) {
      appLogger.d('Hover preview unavailable', error: error, stackTrace: stackTrace);
      await stop();
    }
  }

  /// Without sound there is no audio track to fetch and decode either.
  Future<void> _applySound(Player player) async {
    await player.setProperty('mute', muted ? 'yes' : 'no');
    await player.setProperty('aid', muted ? 'no' : 'auto');
  }

  Future<void> toggleMuted() async {
    HoverPreview._muted = !HoverPreview._muted;
    notifyListeners();
    final player = this.player;
    if (player != null) await _applySound(player);
  }

  Future<void> stop() => _stopping ??= _stop();

  Future<void> _stop() async {
    _timeout?.cancel();
    final player = this.player;
    this.player = null;
    hasPicture.value = false;
    if (!_disposed) notifyListeners();
    unawaited(_firstPicture?.cancel());
    unawaited(_finished?.cancel());
    if (!identical(_current, this)) return;
    _current = null;
    if (player != null) {
      final done = player.stop().catchError((Object error) {
        appLogger.d('Hover preview did not stop cleanly', error: error);
      });
      _previous = done;
      await done;
    }
    if (_current == null) _PreviewEngine.release();
  }

  @override
  void dispose() {
    _disposed = true;
    hasPicture.dispose();
    super.dispose();
  }
}
