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
import 'media_card.dart';
import 'optimized_media_image.dart';

/// A title that widens where it stands when the mouse rests on it, pushing its
/// neighbours aside, and plays a piece of the film. One at a time, desktop only.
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

  /// Whether titles make room for each other here.
  static bool movesTitles(BuildContext context) => PlatformDetector.usesTopNavigation(context);

  /// Closes the open preview, if any.
  static void dismiss() => _open?.close();

  /// Closes the open title unless the mouse is on it, or on a neighbour that
  /// is about to take over from it.
  static void _closeIfLeft() {
    Timer(const Duration(milliseconds: 90), () {
      final open = _open;
      if (open == null || open.entered || identical(_hovered?._slide, open.slide)) return;
      open.close();
    });
  }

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
    open.close(duration: _RowSlide.hurried);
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

/// The titles that stand side by side in [sliver] and make room for the one
/// under the mouse.
class SliverHoverPreviewRow extends StatefulWidget {
  const SliverHoverPreviewRow({super.key, required this.sliver});

  final Widget sliver;

  @override
  State<SliverHoverPreviewRow> createState() => _SliverHoverPreviewRowState();
}

class _SliverHoverPreviewRowState extends State<SliverHoverPreviewRow> with SingleTickerProviderStateMixin {
  late final _RowSlide _slide = _RowSlide(this);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // A page that goes out of sight stands still, and its cards with it.
    if (!TickerMode.valuesOf(context).enabled) _slide.clear();
  }

  @override
  void dispose() {
    _slide.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _RowScope(
    slide: _slide,
    child: _SliverMovedHits(slide: _slide, sliver: widget.sliver),
  );
}

class _RowScope extends InheritedWidget {
  const _RowScope({required this.slide, required super.child});

  final _RowSlide slide;

  @override
  bool updateShouldNotify(_RowScope oldWidget) => !identical(slide, oldWidget.slide);
}

/// Moves a row: the open title, the one closing and all their neighbours run
/// on this one clock, so their edges stay together.
class _RowSlide {
  _RowSlide(TickerProvider vsync) : _clock = AnimationController(vsync: vsync, value: 1) {
    _clock.addStatusListener((status) {
      if (status != AnimationStatus.completed) return;
      for (final card in cards.toList()) {
        card.isClosed ? card.remove() : card.settled.value = true;
      }
    });
  }

  static const opening = Duration(milliseconds: 420);
  static const closing = Duration(milliseconds: 260);

  /// Out of the way of a page that scrolls.
  static const hurried = Duration(milliseconds: 150);
  static const Curve _curve = Cubic(0.4, 0, 0.15, 1);

  final AnimationController _clock;
  final Set<_HoverPreviewRegionState> regions = {};

  /// The open title and those still closing.
  final List<_PreviewHandle> cards = [];
  bool _disposed = false;

  Listenable get ticks => _clock;
  double get progress => _curve.transform(_clock.value);

  _PreviewHandle? get open => cards.where((card) => !card.isClosed).firstOrNull;

  /// Sends everything from where it is now to where it belongs.
  void run(Duration duration) {
    if (_disposed) return;
    final open = this.open;
    final opened = open?.region.rest;
    for (final region in regions) {
      final rest = region.rest;
      final target = open == null || opened == null || rest == null || !_sameLine(opened, rest)
          ? 0.0
          : open.pushOn(rest, opened);
      region.push = (from: region.shift, to: identical(region, open?.region) ? 0 : target);
    }
    for (final card in cards) {
      card.aim();
    }
    _clock
      ..duration = duration
      ..forward(from: 0);
  }

  static bool _sameLine(Rect a, Rect b) => (a.center.dy - b.center.dy).abs() < math.min(a.height, b.height) / 2;

  /// The neighbour that is seen at [position] (in [view]'s own coordinates)
  /// while a title is open, and whether the row was moved there at all.
  ({bool moved, RenderBox? box}) at(Offset position, RenderObject view) {
    final open = this.open;
    if (open == null) return (moved: false, box: null);
    final line = open.region.box;
    if (line == null) return (moved: false, box: null);
    final lineRect = MatrixUtils.transformRect(line.getTransformTo(view), Offset.zero & line.size);
    if (position.dy < lineRect.top || position.dy >= lineRect.bottom) return (moved: false, box: null);
    for (final region in regions) {
      final box = region.box;
      if (box == null || identical(region, open.region)) continue;
      final rect = MatrixUtils.transformRect(box.getTransformTo(view), Offset.zero & box.size);
      if (rect.translate(region.shift, 0).contains(position)) return (moved: true, box: box);
    }
    return (moved: true, box: null);
  }

  double shiftOf(RenderBox box) => regions.where((region) => identical(region.box, box)).firstOrNull?.shift ?? 0;

  /// Takes every card away at once.
  void clear() {
    for (final card in cards.toList()) {
      card.close(immediately: true);
    }
  }

  void dispose() {
    _disposed = true;
    clear();
    _clock.dispose();
  }
}

/// Finds titles where they are seen instead of where the list laid them out.
class _SliverMovedHits extends SingleChildRenderObjectWidget {
  const _SliverMovedHits({required this.slide, required Widget sliver}) : super(child: sliver);

  final _RowSlide slide;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderSliverMovedHits(slide);
}

class _RenderSliverMovedHits extends RenderProxySliver {
  _RenderSliverMovedHits(this.slide);

  /// Lives as long as the row's state, as this does.
  final _RowSlide slide;

  @override
  bool hitTest(SliverHitTestResult result, {required double mainAxisPosition, required double crossAxisPosition}) {
    final position = constraints.axis == Axis.horizontal
        ? Offset(mainAxisPosition, crossAxisPosition)
        : Offset(crossAxisPosition, mainAxisPosition);
    final (:moved, :box) = slide.at(position, this);
    if (!moved) {
      return super.hitTest(result, mainAxisPosition: mainAxisPosition, crossAxisPosition: crossAxisPosition);
    }
    if (box == null) return false;
    return BoxHitTestResult.wrap(result).addWithPaintTransform(
      transform: Matrix4.translationValues(slide.shiftOf(box), 0, 0)..multiply(box.getTransformTo(this)),
      position: position,
      hitTest: (result, position) => box.hitTest(result, position: position),
    );
  }
}

/// A title that makes room for its neighbours, and widens itself under the
/// mouse if it has an [item] to show.
class HoverPreviewRegion extends StatefulWidget {
  const HoverPreviewRegion({super.key, required this.item, required this.onOpen, required this.child});

  /// Null for a title that only makes room.
  final MediaItem? item;

  /// Opens the title, as a click on the card does.
  final VoidCallback onOpen;
  final Widget child;

  @override
  State<HoverPreviewRegion> createState() => _HoverPreviewRegionState();
}

class _HoverPreviewRegionState extends State<HoverPreviewRegion> with SingleTickerProviderStateMixin {
  Timer? _glance;
  Timer? _dwell;
  _PreviewHandle? _handle;
  _RowSlide? _slide;

  /// For a title that stands alone.
  _RowSlide? _ownSlide;

  /// Where the row moves this title, and from where.
  ({double from, double to}) push = (from: 0, to: 0);

  double get shift {
    final slide = _slide;
    return slide == null ? 0 : push.from + (push.to - push.from) * slide.progress;
  }

  RenderBox? get box {
    if (!mounted) return null;
    final box = context.findRenderObject();
    return box is RenderBox && box.attached && box.hasSize ? box : null;
  }

  /// Where the title stands in the window when nothing is open.
  Rect? get rest {
    final box = this.box;
    return box == null ? null : box.localToGlobal(Offset.zero) & box.size;
  }

  @override
  void initState() {
    super.initState();
    HoverPreview._addRegion();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final slide = context.dependOnInheritedWidgetOfExactType<_RowScope>()?.slide ?? (_ownSlide ??= _RowSlide(this));
    if (identical(slide, _slide)) return;
    _handle?.close(immediately: true);
    _slide?.regions.remove(this);
    push = (from: 0, to: 0);
    _slide = slide..regions.add(this);
  }

  @override
  void dispose() {
    _cancel();
    _handle?.close(immediately: true);
    _slide?.regions.remove(this);
    _ownSlide?.dispose();
    if (HoverPreview._hovered == this) HoverPreview._hovered = null;
    HoverPreview._removeRegion();
    super.dispose();
  }

  /// Opens the title once the mouse has rested here for [dwell].
  void _await(Duration dwell) {
    _cancel();
    _glance = Timer(HoverPreview._glance, _prepare);
    _dwell = Timer(dwell, _show);
  }

  void _cancel() {
    _glance?.cancel();
    _dwell?.cancel();
  }

  /// The title and the space around it, or null where none may open.
  ({OverlayState overlay, Rect card, Size bounds})? _place() {
    if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return null;
    final overlay = Overlay.of(context);
    final box = this.box;
    final overlayBox = overlay.context.findRenderObject();
    if (box == null || overlayBox is! RenderBox) return null;
    final card = box.localToGlobal(Offset.zero, ancestor: overlayBox) & box.size;
    return (overlay: overlay, card: card, bounds: overlayBox.size);
  }

  void _prepare() {
    final place = _place();
    final item = widget.item;
    if (place == null || item == null) return;
    _prepareArt();
    _PreviewPlayback.prepare(item, context.getMediaClientForItemOrNull(item));
  }

  void _prepareArt() {
    final place = _place();
    final item = widget.item;
    if (place == null || item == null) return;
    final client = context.getMediaClientForItemOrNull(item);
    final size = _PreviewLayout.sizeFor(place.card, place.bounds);
    unawaited(
      OptimizedMediaImage.precache(
        context,
        client: client,
        imagePath: _previewArt(item),
        width: size.width,
        height: size.height - _PreviewLayout.infoHeight,
        imageType: ImageType.art,
      ),
    );
  }

  /// The titles on either side, where the mouse is likely to go next.
  void _prepareNeighbours(Rect card) {
    for (final region in _slide!.regions) {
      final rest = identical(region, this) ? null : region.rest;
      if (rest == null || !_RowSlide._sameLine(rest, card)) continue;
      if ((rest.center.dx - card.center.dx).abs() < card.width * 1.5) region._prepareArt();
    }
  }

  void _show() {
    final place = _place();
    final item = widget.item;
    final slide = _slide;
    if (place == null || item == null || slide == null || _handle != null) return;
    final before = HoverPreview._open;
    // A neighbour closes in the same movement that opens this one.
    if (before != null) before.close(run: !identical(before.slide, slide));
    final layout = _PreviewLayout(place.card, place.bounds, _mouse - _overlayOrigin(place.overlay));
    final page = _PageDrift.of(context);
    page.bringIntoView(layout);
    _handle = _PreviewHandle(
      region: this,
      page: page,
      slide: slide,
      overlay: place.overlay,
      item: item,
      client: context.getMediaClientForItemOrNull(item),
      layout: layout,
      onOpen: widget.onOpen,
      theme: InheritedTheme.capture(from: context, to: place.overlay.context),
      onClosed: () => _handle = null,
    );
    slide.run(_RowSlide.opening);
    _prepareNeighbours(place.card);
  }

  static Offset _overlayOrigin(OverlayState overlay) =>
      (overlay.context.findRenderObject()! as RenderBox).localToGlobal(Offset.zero);

  Offset _mouse = Offset.zero;

  @override
  Widget build(BuildContext context) {
    final moved = _Pushed(
      region: this,
      slide: _slide!,
      child: RepaintBoundary(child: widget.child),
    );
    if (widget.item == null) return moved;
    return Listener(
      onPointerDown: (_) {
        _cancel();
        HoverPreview.dismiss();
      },
      child: MouseRegion(
        onEnter: (event) {
          _mouse = event.position;
          // A held button is a drag or a click in progress, not a look.
          if (event.buttons != 0) return;
          HoverPreview._hovered = this;
          _cancel();
          if (HoverPreview._restsAfterScroll(event.position)) return;
          final closed = HoverPreview._sinceClosed;
          final onAStreak = HoverPreview._open != null || (closed.isRunning && closed.elapsed < HoverPreview._streak);
          _await(onAStreak ? HoverPreview._nextDwell : HoverPreview._dwell);
        },
        onHover: (event) {
          _mouse = event.position;
          if (HoverPreview._scrolledAt == null || HoverPreview._restsAfterScroll(event.position)) return;
          _await(HoverPreview._dwell);
        },
        onExit: (_) {
          if (HoverPreview._hovered == this) HoverPreview._hovered = null;
          _cancel();
          HoverPreview._closeIfLeft();
        },
        child: moved,
      ),
    );
  }
}

/// Paints a title where its row has moved it.
class _Pushed extends SingleChildRenderObjectWidget {
  const _Pushed({required this.region, required this.slide, required super.child});

  final _HoverPreviewRegionState region;
  final _RowSlide slide;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderPushed(region, slide);

  @override
  void updateRenderObject(BuildContext context, _RenderPushed renderObject) => renderObject.slide = slide;
}

class _RenderPushed extends RenderProxyBox {
  _RenderPushed(this._region, this._slide);

  final _HoverPreviewRegionState _region;
  _RowSlide _slide;
  double _painted = 0;
  bool _paintedHidden = false;

  /// Once the open card covers the poster, nothing of it may peek out.
  bool get _hidden => (_region._handle?.now.shown ?? 0) >= 0.5;

  set slide(_RowSlide value) {
    if (identical(value, _slide)) return;
    if (attached) _slide.ticks.removeListener(_tick);
    _slide = value;
    if (attached) _slide.ticks.addListener(_tick);
    markNeedsPaint();
  }

  void _tick() {
    if (_region.shift != _painted || _hidden != _paintedHidden) markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _slide.ticks.addListener(_tick);
  }

  @override
  void detach() {
    _slide.ticks.removeListener(_tick);
    super.detach();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    _painted = _region.shift;
    _paintedHidden = _hidden;
    if (_paintedHidden) return;
    super.paint(context, offset.translate(_painted, 0));
  }
}

String? _previewArt(MediaItem item) =>
    item.heroArtCandidates(containerAspectRatio: 16 / 9).firstOrNull ?? item.thumbPath;

/// How far a title at [card] widens, and to which side.
class _PreviewLayout {
  _PreviewLayout(this.card, Size bounds, Offset mouse) {
    final size = sizeFor(card, bounds);
    // In line with the first and last title of the page, wherever they stand.
    final low = card.left < 0 ? _margin : math.min(_margin, card.left);
    final high = bounds.width - (card.right > bounds.width ? _margin : math.min(_margin, bounds.width - card.right));
    final (left, right) = _along(card.left, card.right, size.width, low, high, mouse.dx);
    final (top, bottom) = _along(card.top, card.bottom, size.height, 76, bounds.height - 16, mouse.dy);
    open = Offset(left, top) & size;
    missing = Offset(right, bottom);
  }

  /// Where a title of [extent] goes that stood from [start] to [end], and how
  /// far that lies outside [low] to [high].
  ///
  /// It never gets out of its old place, so that its neighbours are only ever
  /// pushed away, and never out from under the mouse.
  static (double from, double missing) _along(
    double start,
    double end,
    double extent,
    double low,
    double high,
    double mouse,
  ) {
    var from = (start + end - extent) / 2;
    from = from.clamp(low, math.max(low, high - extent)).toDouble();
    from = from.clamp(mouse - extent + 8, mouse - 8).toDouble();
    from = from.clamp(end - extent, math.max(start, end - extent)).toDouble();
    final within = from.clamp(low, math.max(low, high - extent)).clamp(mouse - extent + 1, mouse - 1).toDouble();
    return (from, within - from);
  }

  static const double _margin = PlatformDetector.desktopPageGutter - 3;

  static const double infoHeight = 74;
  static const double _leastWidth = 380;

  /// As tall as the title was, unless that leaves too little for a picture.
  static Size sizeFor(Rect card, Size bounds) {
    final height = math.max(card.height, _leastWidth * 9 / 16 + infoHeight);
    final most = math.max(_leastWidth, bounds.width * 0.45);
    final width = math.max(math.min((height - infoHeight) * 16 / 9, most), card.width * 1.15);
    return Size(math.min(width, bounds.width - 32), height);
  }

  final Rect card;

  /// The open size, over the title's old place.
  late Rect open;

  /// How far [open] has to move to be in sight.
  late final Offset missing;
}

/// Follows the page and the row a title stands in as they scroll.
class _PageDrift {
  _PageDrift._(this._across, this._down) : _startAcross = _across?.pixels ?? 0, _startDown = _down?.pixels ?? 0;

  factory _PageDrift.of(BuildContext context) => _PageDrift._(
    Scrollable.maybeOf(context, axis: Axis.horizontal)?.position,
    Scrollable.maybeOf(context, axis: Axis.vertical)?.position,
  );

  final ScrollPosition? _across;
  final ScrollPosition? _down;
  final double _startAcross;
  final double _startDown;

  late final Listenable changes = Listenable.merge([_across, _down]);

  /// How far the title has moved since.
  Offset get offset =>
      Offset(_startAcross - (_across?.pixels ?? _startAcross), _startDown - (_down?.pixels ?? _startDown));

  /// Scrolls a title that the window cuts off into sight while it opens. What
  /// the page can't give, the title moves by itself.
  void bringIntoView(_PreviewLayout layout) {
    final moved = Offset(_scroll(_across, layout.missing.dx), _scroll(_down, layout.missing.dy));
    layout.open = layout.open.shift(layout.missing - moved);
  }

  static double _scroll(ScrollPosition? position, double by) {
    if (position == null || by.abs() < 1) return 0;
    final from = position.pixels;
    final to = (from - by).clamp(position.minScrollExtent, position.maxScrollExtent).toDouble();
    if (to == from) return 0;
    unawaited(position.animateTo(to, duration: _RowSlide.opening, curve: _RowSlide._curve));
    return from - to;
  }
}

class _PreviewHandle {
  _PreviewHandle({
    required this.region,
    required this.slide,
    required this.page,
    required this.overlay,
    required this.item,
    required this.client,
    required this.layout,
    required this.onOpen,
    required this.theme,
    required this.onClosed,
  }) {
    HoverPreview._open = this;
    // The title may still be on its way back from an earlier push.
    _from = _to = (rect: layout.card.translate(region.shift, 0), shown: 0);
    slide.cards.add(this);
    entry = OverlayEntry(
      builder: (_) => theme.wrap(_PreviewCard(key: _key, handle: this)),
    );
    overlay.insert(entry);
  }

  final _HoverPreviewRegionState region;
  final _RowSlide slide;
  final _PageDrift page;
  final OverlayState overlay;
  final MediaItem item;
  final MediaServerClient? client;
  final _PreviewLayout layout;
  final VoidCallback onOpen;
  final CapturedThemes theme;
  final VoidCallback onClosed;
  late final OverlayEntry entry;
  final GlobalKey<_PreviewCardState> _key = GlobalKey();
  final GlobalKey _surface = GlobalKey();

  /// Whether the title has stopped growing.
  final ValueNotifier<bool> settled = ValueNotifier(false);
  bool entered = false;
  bool _closed = false;
  bool _removed = false;
  Timer? _overdue;

  bool get isClosed => _closed;

  late ({Rect rect, double shown}) _from;
  late ({Rect rect, double shown}) _to;

  /// Where the card is right now, and how much of it shows over the poster.
  ({Rect rect, double shown}) get now {
    final progress = slide.progress;
    return (
      rect: Rect.lerp(_from.rect, _to.rect, progress)!,
      shown: _from.shown + (_to.shown - _from.shown) * progress,
    );
  }

  /// Heads for the open size, or back to the poster wherever that goes.
  void aim() {
    _from = now;
    _to = _closed ? (rect: layout.card.translate(region.push.to, 0), shown: 0) : (rect: layout.open, shown: 1);
  }

  /// How far this open card, whose own title rests at [mine], pushes the one
  /// at [other].
  double pushOn(Rect other, Rect mine) =>
      other.center.dx < mine.center.dx ? layout.open.left - layout.card.left : layout.open.right - layout.card.right;

  bool covers(Offset position) {
    final box = _surface.currentContext?.findRenderObject();
    return box is RenderBox && box.hasSize && box.size.contains(box.globalToLocal(position));
  }

  /// With [run] false the caller sets the row in motion itself.
  void close({bool immediately = false, bool run = true, Duration duration = _RowSlide.closing}) {
    if (_closed) {
      if (immediately) _removeAfterFrame();
      return;
    }
    _closed = true;
    if (HoverPreview._open == this) HoverPreview._open = null;
    HoverPreview._sinceClosed
      ..reset()
      ..start();
    onClosed();
    if (immediately || _key.currentState == null) {
      _removeAfterFrame();
    } else if (now.shown == 0) {
      // It never got to show.
      remove();
    } else {
      _key.currentState!.leave();
      // Should the row stand still before it is done.
      _overdue = Timer(duration * 2, remove);
    }
    if (!run) return;
    if (immediately) {
      // The tree may be on its way out, and the row with it.
      WidgetsBinding.instance.addPostFrameCallback((_) => slide.run(duration));
    } else {
      slide.run(duration);
    }
  }

  void _removeAfterFrame() => WidgetsBinding.instance.addPostFrameCallback((_) => remove());

  void remove() {
    if (_removed) return;
    _removed = true;
    _overdue?.cancel();
    slide.cards.remove(this);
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

class _PreviewCardState extends State<_PreviewCard> with SingleTickerProviderStateMixin {
  /// The still over the moving picture, which it gives way to.
  late final AnimationController _still = AnimationController(
    vsync: this,
    value: 1,
    duration: const Duration(milliseconds: 320),
  );
  late final Animation<double> _stillOpacity = _still.drive(CurveTween(curve: Curves.easeOut));
  late final _PreviewPlayback _playback = _PreviewPlayback(widget.handle.item, widget.handle.client);

  /// The picture sits in the window at fixed coordinates, so it is only shown
  /// once the card has stopped growing.
  bool get _settled => widget.handle.settled.value;

  MediaItem get _item => widget.handle.item;

  @override
  void initState() {
    super.initState();
    widget.handle.settled.addListener(_syncStill);
    _playback.addListener(_syncStill);
    unawaited(_playback.start());
  }

  @override
  void dispose() {
    widget.handle.settled.removeListener(_syncStill);
    _playback.removeListener(_syncStill);
    unawaited(_playback.stop());
    _playback.dispose();
    _still.dispose();
    super.dispose();
  }

  void _syncStill() {
    if (_settled && _playback.hasPicture.value) {
      unawaited(_still.reverse());
    } else {
      _still.value = 1;
    }
  }

  void leave() => unawaited(_playback.stop());

  void _run(VoidCallback action) {
    widget.handle.close();
    action();
  }

  static const _radius = BorderRadius.all(Radius.circular(14));

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final handle = widget.handle;
    final size = handle.layout.open.deflate(MediaCard.gridCardPadding.left).size;
    final mediaHeight = size.height - _PreviewLayout.infoHeight;

    // Laid out and painted once at its full size; the growing window on it is
    // all that moves.
    final content = RepaintBoundary(
      child: Material(
        color: tk.surface,
        child: Column(
          children: [
            GestureDetector(
              onTap: () => _run(handle.onOpen),
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: SizedBox(height: mediaHeight, width: size.width, child: _buildPicture(size.width, mediaHeight)),
              ),
            ),
            Expanded(child: _buildInfo(tk)),
          ],
        ),
      ),
    );
    final surface = MouseRegion(
      onEnter: (_) => handle.entered = true,
      onExit: (_) {
        handle.entered = false;
        HoverPreview._closeIfLeft();
      },
      child: content,
    );

    return AnimatedBuilder(
      animation: Listenable.merge([handle.slide.ticks, handle.page.changes]),
      child: surface,
      builder: (context, child) {
        final (:rect, :shown) = handle.now;
        // The poster's own margin, so the gaps in the row stay as they were.
        final window = rect.shift(handle.page.offset).deflate(MediaCard.gridCardPadding.left);
        final full = handle.layout.open.deflate(MediaCard.gridCardPadding.left);
        return Stack(
          children: [
            Positioned.fromRect(
              rect: window,
              child: _TouchableWhileOpen(
                key: handle._surface,
                handle: handle,
                child: Opacity(
                  opacity: (shown * 2.5).clamp(0.0, 1.0),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: _radius,
                      boxShadow: [
                        BoxShadow(
                          color: Color.lerp(
                            Colors.black,
                            tk.auroraColors[1],
                            0.35,
                          )!.withValues(alpha: 0.5 * shown.clamp(0.0, 1.0)),
                          blurRadius: 24,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: _radius,
                      child: OverflowBox(
                        alignment: Alignment(
                          _anchor(rect.left - full.left, full.width - rect.width),
                          _anchor(rect.top - full.top, full.height - rect.height),
                        ),
                        minWidth: full.width,
                        maxWidth: full.width,
                        minHeight: full.height,
                        maxHeight: full.height,
                        child: child,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  /// Keeps the content still while the window on it, [hidden] smaller, opens
  /// from [before] on.
  static double _anchor(double before, double hidden) =>
      hidden <= 0.5 ? 0 : (before / hidden * 2 - 1).clamp(-1.0, 1.0).toDouble();

  Widget _buildPicture(double width, double height) {
    return ListenableBuilder(
      listenable: Listenable.merge([_playback, widget.handle.settled]),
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
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [tk.surface, Color.lerp(tk.surface, tk.auroraColors[2], 0.22)!],
        ),
      ),
      child: Column(
        children: [
          if (progress != null)
            SizedBox(
              height: 3,
              child: ColoredBox(
                color: tk.text.withValues(alpha: 0.18),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: progress.clamp(0.0, 1.0),
                    child: DecoratedBox(
                      decoration: BoxDecoration(gradient: tk.auroraLine),
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
              ),
            ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(left: 14, right: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '$episode$title',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: tk.text,
                            fontSize: 16,
                            height: 1.2,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.3,
                          ),
                        ),
                        const SizedBox(height: 5),
                        // One line: whatever does not fit is left off.
                        ClipRect(
                          child: SizedBox(height: 20, child: MediaFacts(item: _item, fontSize: 12, maxGenres: 1)),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  // Beside the picture's buttons, never on the picture.
                  ListenableBuilder(
                    listenable: _playback,
                    builder: (context, _) => _playback.hasPicture.value
                        ? Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: GlassButton(
                              size: 38,
                              round: true,
                              tooltip: t.common.mute,
                              onPressed: () => unawaited(_playback.toggleMuted()),
                              child: AppIcon(
                                _playback.muted ? Symbols.volume_off_rounded : Symbols.volume_up_rounded,
                                fill: 1,
                              ),
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                  GlassButton(
                    size: 38,
                    round: true,
                    tooltip: t.cinema.moreInfo,
                    onPressed: () => _run(() => unawaited(navigateToMediaItem(widget.handle.overlay.context, _item))),
                    child: const AppIcon(Symbols.info_rounded),
                  ),
                  const SizedBox(width: 6),
                  AuroraButton(
                    height: 38,
                    onPressed: () => _run(
                      () => unawaited(navigateToMediaItem(widget.handle.overlay.context, _item, playDirectly: true)),
                    ),
                    child: AppIcon(Symbols.play_arrow_rounded, fill: 1, size: 24, semanticLabel: t.common.play),
                  ),
                ],
              ),
            ),
          ),
        ],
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
