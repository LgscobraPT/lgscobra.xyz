import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../focus/focusable_wrapper.dart';
import '../../../focus/input_mode_tracker.dart';
import '../../../i18n/strings.g.dart';
import '../../../media/media_item.dart';
import '../../../media/media_server_client.dart';
import '../../../theme/aurora.dart';
import '../../../theme/mono_tokens.dart';
import '../../../utils/media_image_helper.dart';
import '../../../widgets/app_icon.dart';
import 'person_light.dart';
import 'reveal.dart';

/// A poster on the ring.
@immutable
class RingTitle {
  const RingTitle({required this.item, required this.name, required this.note, this.progress, this.isLive = false});

  final MediaItem item;
  final String name;

  /// What became of it, and when.
  final String note;

  /// How far someone is in it, from 0 to 1; null when it is over.
  final double? progress;

  /// On screen at this moment.
  final bool isLive;
}

/// What someone watched last, as posters on a ring that turns: by itself, by
/// hand, or with the arrow keys. The one in front opens.
class PersonRing extends StatefulWidget {
  const PersonRing({
    super.key,
    required this.titles,
    required this.client,
    required this.tone,
    required this.onOpen,
    this.onTurn,
    this.onTakeOff,
    this.posterHeight = 300,
  });

  final List<RingTitle> titles;
  final MediaServerClient? client;
  final LightTone tone;
  final ValueChanged<RingTitle> onOpen;

  /// Where the ring stands, as a place among [titles] with a fraction.
  final ValueChanged<double>? onTurn;

  /// Takes the one in front off the page; null on someone else's.
  final ValueChanged<RingTitle>? onTakeOff;

  /// At most; less where there is no room.
  final double posterHeight;

  /// How many posters fit on it.
  static const most = 16;

  /// What the words below it need.
  static const captionHeight = 74.0;

  @override
  State<PersonRing> createState() => _PersonRingState();
}

class _PersonRingState extends State<PersonRing> with TickerProviderStateMixin {
  static const _rest = Duration(milliseconds: 5200);

  /// Fewer do not close the ring: they stand on the part of it in front.
  static const _closedFrom = 9;

  late final AnimationController _turn = AnimationController.unbounded(vsync: this)..addListener(_onTurned);
  late final AnimationController _arrival = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2100),
  );
  late final Ticker _easing = createTicker(_ease);
  final ValueNotifier<int> _front = ValueNotifier(0);
  final ValueNotifier<int> _frame = ValueNotifier(0);
  final Map<String, _Poster> _posters = {};

  /// Where the mouse leans the ring to, and how far it has got.
  Offset _leanTo = Offset.zero;
  Offset _lean = Offset.zero;
  Duration _easedAt = Duration.zero;
  Timer? _idle;
  bool _touched = false;
  bool _focused = false;
  int? _hovered;
  double _dragSpeed = 0;
  _Ring? _ring;
  bool _started = false;

  List<RingTitle> get _titles => widget.titles;
  bool get _isClosed => _titles.length >= _closedFrom;
  double get _step => 2 * math.pi / (_isClosed ? _titles.length : 13);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _plan();
  }

  @override
  void didUpdateWidget(PersonRing old) {
    super.didUpdateWidget(old);
    final ids = {for (final title in _titles) title.item.globalKey};
    for (final gone in _posters.keys.where((key) => !ids.contains(key)).toList()) {
      _posters.remove(gone)?.dispose();
    }
    if (_titles.length != old.titles.length) {
      // The one in front stays there, or the next takes its place.
      final front = old.titles.isEmpty ? null : old.titles[_front.value.clamp(0, old.titles.length - 1)].item.globalKey;
      final at = _titles.indexWhere((title) => title.item.globalKey == front);
      _turn.value = (at < 0 ? math.min(_front.value, math.max(0, _titles.length - 1)) : at).toDouble();
    }
    _onTurned();
  }

  @override
  void dispose() {
    _idle?.cancel();
    for (final poster in _posters.values) {
      poster.dispose();
    }
    _easing.dispose();
    _turn.dispose();
    _arrival.dispose();
    _front.dispose();
    _frame.dispose();
    super.dispose();
  }

  void _start() {
    if (_started || !mounted) return;
    _started = true;
    if (canMove(context)) {
      unawaited(_arrival.forward().then((_) => _plan()));
    } else {
      _arrival.value = 1;
    }
  }

  void _onTurned() {
    if (_titles.isEmpty) return;
    _front.value = _turn.value.round() % _titles.length;
    widget.onTurn?.call(_turn.value % _titles.length);
  }

  // Pictures.

  _Poster _posterOf(RingTitle title, double width, double height) {
    final known = _posters[title.item.globalKey];
    if (known != null && known.width >= width) return known;
    final poster = _Poster(width: width);
    known?.dispose();
    _posters[title.item.globalKey] = poster;
    final path = title.item.grandparentThumbPath ?? title.item.thumbPath;
    final ratio = MediaImageHelper.artworkPixelRatio(context, imageType: ImageType.poster);
    final url = MediaImageHelper.getOptimizedImageUrl(
      client: widget.client,
      thumbPath: path,
      maxWidth: width,
      maxHeight: height,
      pixelRatio: ratio,
      imageType: ImageType.poster,
    );
    if (url.isEmpty) return poster;
    final (memWidth, memHeight) = MediaImageHelper.getMemCacheDimensions(
      displayWidth: (width * ratio).round(),
      displayHeight: (height * ratio).round(),
      imageType: ImageType.poster,
    );
    poster.load(
      MediaImageHelper.serverArtworkProvider(imageUrl: url, memWidth: memWidth, memHeight: memHeight),
      createLocalImageConfiguration(context),
      onReady: () {
        if (!mounted) return;
        if (!canMove(context)) poster.shown = 1;
        _wake();
      },
    );
    return poster;
  }

  // Small movements: the lean, and pictures that fade in.

  void _wake() {
    if (_easing.isActive) return;
    _easedAt = Duration.zero;
    unawaited(_easing.start());
  }

  void _ease(Duration elapsed) {
    final passed = (elapsed - _easedAt).inMicroseconds / Duration.microsecondsPerSecond;
    _easedAt = elapsed;
    final way = _leanTo - _lean;
    _lean += way * (1 - math.pow(0.004, passed)).toDouble();
    var resting = way.distance < 0.002;
    for (final poster in _posters.values) {
      if (poster.image == null || poster.shown >= 1) continue;
      poster.shown = math.min(1, poster.shown + passed / 0.45);
      resting = resting && poster.shown >= 1;
    }
    _frame.value++;
    if (resting) _easing.stop();
  }

  // Turning.

  void _plan() {
    _idle?.cancel();
    _idle = null;
    if (_touched || !_isClosed || !_arrival.isCompleted) return;
    if (!TickerMode.valuesOf(context).enabled || !canMove(context)) return;
    _idle = Timer.periodic(_rest, (_) {
      if (_hovered != null || _focused || !isInView(context, margin: 120)) return;
      unawaited(
        _turn.animateTo(
          _turn.value.roundToDouble() + 1,
          duration: const Duration(milliseconds: 1300),
          curve: Curves.easeInOutCubic,
        ),
      );
    });
  }

  void _touch() {
    _touched = true;
    _idle?.cancel();
  }

  void _go(double to, {double speed = 0}) {
    final target = _isClosed ? to : to.clamp(0.0, _titles.length - 1.0);
    if (!canMove(context)) {
      _turn.value = target;
      return;
    }
    unawaited(
      _turn.animateWith(
        SpringSimulation(
          SpringDescription.withDampingRatio(mass: 1, stiffness: 90, ratio: 0.86),
          _turn.value,
          target,
          speed,
        ),
      ),
    );
  }

  /// Returns whether there was anywhere to go.
  bool _turnBy(int places) {
    final to = _turn.value.roundToDouble() + places;
    if (!_isClosed && (to < 0 || to > _titles.length - 1)) return false;
    _touch();
    _go(to);
    return true;
  }

  void _press(int index) {
    _touch();
    if (index == _front.value) {
      widget.onOpen(_titles[index]);
      return;
    }
    var places = index - _front.value;
    if (_isClosed) {
      final half = _titles.length ~/ 2;
      if (places > half) places -= _titles.length;
      if (places < -half) places += _titles.length;
    }
    _go(_turn.value.roundToDouble() + places);
  }

  void _dragged(DragUpdateDetails details) {
    final ring = _ring;
    if (ring == null) return;
    _touch();
    final next = _turn.value - details.delta.dx / ring.spacing;
    _turn.value = _isClosed ? next : next.clamp(-0.4, _titles.length - 0.6);
  }

  void _released(DragEndDetails details) {
    final ring = _ring;
    if (ring == null) return;
    _dragSpeed = -details.velocity.pixelsPerSecond.dx / ring.spacing;
    _go((_turn.value + _dragSpeed * 0.32).roundToDouble(), speed: _dragSpeed);
  }

  void _pointed(Offset at, Size size) {
    final over = _ring?.hit(at);
    if (over != _hovered) setState(() => _hovered = over);
    if (!canMove(context)) return;
    _leanTo = Offset(at.dx / size.width * 2 - 1, at.dy / size.height * 2 - 1);
    _wake();
  }

  void _left() {
    if (_hovered != null) setState(() => _hovered = null);
    _leanTo = Offset.zero;
    if (canMove(context)) _wake();
  }

  @override
  Widget build(BuildContext context) {
    if (_titles.isEmpty) return const SizedBox.shrink();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
    final keyboard = InputModeTracker.isKeyboardMode(context);
    return FocusableWrapper(
      delegateFocusBorder: true,
      disableScale: true,
      descendantsAreFocusable: false,
      semanticLabel: t.people.recent,
      semanticValue: _titles[_front.value.clamp(0, _titles.length - 1)].name,
      onFocusChange: (focused) => setState(() => _focused = focused),
      onSelect: () => widget.onOpen(_titles[_front.value]),
      enableLongPress: widget.onTakeOff != null,
      onLongPress: widget.onTakeOff == null ? null : () => widget.onTakeOff!(_titles[_front.value]),
      onNavigateLeft: () => _turnBy(-1),
      onNavigateRight: () => _turnBy(1),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = Size(constraints.maxWidth, constraints.maxHeight - PersonRing.captionHeight);
          final ring = _ring = _Ring.fit(
            size,
            count: _titles.length,
            step: _step,
            isClosed: _isClosed,
            tallest: widget.posterHeight,
          );
          for (final title in _titles) {
            _posterOf(title, ring.poster.width, ring.poster.height);
          }
          return Column(
            children: [
              SizedBox.fromSize(
                size: size,
                child: MouseRegion(
                  cursor: _hovered == null ? SystemMouseCursors.grab : SystemMouseCursors.click,
                  onHover: (event) => _pointed(event.localPosition, size),
                  onExit: (_) => _left(),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapUp: (details) {
                      if (_ring?.hit(details.localPosition) case final index?) _press(index);
                    },
                    onHorizontalDragStart: (_) => _turn.stop(),
                    onHorizontalDragUpdate: _dragged,
                    onHorizontalDragEnd: _released,
                    child: RepaintBoundary(
                      child: CustomPaint(
                        size: size,
                        painter: _RingPainter(
                          ring: ring,
                          titles: _titles,
                          posters: _posters,
                          turn: _turn,
                          arrival: _arrival,
                          lean: () => _lean,
                          frame: _frame,
                          tone: widget.tone,
                          bg: tokens(context).bg,
                          hovered: _hovered,
                          focused: _focused && keyboard,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              SizedBox(height: PersonRing.captionHeight, child: _buildCaption(context)),
            ],
          );
        },
      ),
    );
  }

  Widget _buildCaption(BuildContext context) {
    final tk = tokens(context);
    return ValueListenableBuilder(
      valueListenable: _front,
      builder: (context, front, _) {
        final title = _titles[front.clamp(0, _titles.length - 1)];
        final many = _titles.length > 1;
        return Row(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (many) _step1(Symbols.chevron_left_rounded, t.people.newer, -1, _isClosed || front > 0),
            const SizedBox(width: 10),
            // As wide for every title, so that the arrows stay where they are.
            Flexible(
              child: Container(
                width: 230,
                alignment: Alignment.topCenter,
                child: AnimatedSwitcher(
                  duration: canMove(context) ? const Duration(milliseconds: 260) : Duration.zero,
                  child: Column(
                    key: ValueKey(title.item.globalKey),
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: tk.text, fontSize: 17, height: 1.3, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        title.note,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: title.isLive ? widget.tone.mark : tk.text.withValues(alpha: 0.68),
                          fontSize: 13.5,
                          height: 1.35,
                          fontWeight: title.isLive ? FontWeight.w600 : FontWeight.w400,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            if (many) _step1(Symbols.chevron_right_rounded, t.people.older, 1, _isClosed || front < _titles.length - 1),
            if (widget.onTakeOff case final takeOff?)
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: GlassButton(
                  size: 36,
                  round: true,
                  tooltip: t.people.takeOff,
                  onPressed: () => takeOff(title),
                  child: const AppIcon(Symbols.visibility_off_rounded, size: 18),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _step1(IconData icon, String tooltip, int by, bool enabled) => Opacity(
    opacity: enabled ? 1 : 0.35,
    child: GlassButton(
      size: 36,
      round: true,
      tooltip: tooltip,
      onPressed: () => _turnBy(by),
      child: AppIcon(icon, size: 22),
    ),
  );
}

/// A poster on its way from the server.
class _Poster {
  _Poster({required this.width});

  /// It was asked for at this size.
  final double width;
  ui.Image? image;

  /// The same at half its width, for seeing it from the side: shrunk while it
  /// is drawn, thin letters would lose parts.
  ui.Image? narrow;

  /// From 0 to 1, as it fades in.
  double shown = 0;
  ImageStream? _stream;
  ImageStreamListener? _listener;
  ImageInfo? _info;

  void load(ImageProvider provider, ImageConfiguration configuration, {required VoidCallback onReady}) {
    final listener = _listener = ImageStreamListener((info, _) {
      _info?.dispose();
      _info = info;
      image = info.image;
      narrow?.dispose();
      narrow = _narrowed(info.image);
      onReady();
    }, onError: (_, _) {});
    _stream = provider.resolve(configuration)..addListener(listener);
  }

  static ui.Image _narrowed(ui.Image image) {
    final recorder = ui.PictureRecorder();
    final size = Size((image.width / 2).ceilToDouble(), image.height.toDouble());
    Canvas(recorder).drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), size.height),
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.low,
    );
    final picture = recorder.endRecording();
    try {
      return picture.toImageSync(size.width.toInt(), size.height.toInt());
    } finally {
      picture.dispose();
    }
  }

  void dispose() {
    if (_listener case final listener?) _stream?.removeListener(listener);
    _info?.dispose();
    _info = null;
    image = null;
    narrow?.dispose();
    narrow = null;
  }
}

/// Where everything on the ring is, seen from a little above.
class _Ring {
  _Ring({
    required this.size,
    required this.count,
    required this.step,
    required this.isClosed,
    required this.radius,
    required this.poster,
    required this.center,
  });

  /// As large as it can be in [size].
  factory _Ring.fit(
    Size size, {
    required int count,
    required double step,
    required bool isClosed,
    required double tallest,
  }) {
    // The widest it gets, in radii: its sides are further away and so smaller.
    const reach = 0.70;
    final apart = 2 * math.sin(step / 2) / _gap;
    var width = math.min(tallest, size.height * 0.68) / 1.5;
    var radius = width / apart;
    // Room for the poster at the side too, seen almost from its edge.
    final widest = (size.width / 2) / (reach + 0.22 * apart);
    if (radius > widest && isClosed) {
      radius = widest;
      width = math.max(radius * apart, math.min(width, size.width * 0.36));
    }
    final poster = Size(width, width * 1.5);
    return _Ring(
      size: size,
      count: count,
      step: step,
      isClosed: isClosed,
      radius: radius,
      poster: poster,
      center: Offset(size.width / 2, size.height - poster.height / 2 - size.height * 0.10),
    );
  }

  /// From one poster to the next in front, as a part of its width.
  static const _gap = 1.05;

  /// How far away the eye is, in radii.
  static const _eye = 1.75;

  final Size size;
  final int count;
  final double step;
  final bool isClosed;
  final double radius;
  final Size poster;

  /// Of the poster in front.
  final Offset center;

  double get spacing => radius * math.sin(step);

  List<_Place> _last = const [];

  /// The posters from the furthest to the nearest, with the ring at [turn].
  List<_Place> places(double turn, {double spread = 1, Offset lean = Offset.zero}) {
    final radius = this.radius * spread;
    final tilt = 0.27 + lean.dy * 0.05;
    final places = <_Place>[];
    for (var i = 0; i < count; i++) {
      final angle = (i - turn) * step + lean.dx * 0.09;
      final depth = radius * (math.cos(angle) - 1);
      final matrix = Matrix4.translationValues(center.dx, center.dy, 0)
        ..multiply(Matrix4.identity()..setEntry(3, 2, -1 / (this.radius * _eye)))
        ..multiply(Matrix4.translationValues(radius * math.sin(angle), depth * tilt, depth))
        ..multiply(Matrix4.rotationY(angle));
      places.add(_Place(index: i, nearness: (math.cos(angle) + 1) / 2, angle: angle, matrix: matrix));
    }
    places.sort((a, b) => a.nearness.compareTo(b.nearness));
    return _last = places;
  }

  /// The poster at [point], as it was last painted.
  int? hit(Offset point) {
    final (w, h) = (poster.width / 2, poster.height / 2);
    for (final place in _last.reversed) {
      final corners = [
        for (final corner in [Offset(-w, -h), Offset(w, -h), Offset(w, h), Offset(-w, h)])
          MatrixUtils.transformPoint(place.matrix, corner),
      ];
      var left = 0;
      for (var i = 0; i < 4; i++) {
        final (a, b) = (corners[i], corners[(i + 1) % 4]);
        if ((b.dx - a.dx) * (point.dy - a.dy) - (b.dy - a.dy) * (point.dx - a.dx) >= 0) left++;
      }
      // From behind, its corners go the other way round.
      if (left == 4 || left == 0) return place.index;
    }
    return null;
  }
}

class _Place {
  const _Place({required this.index, required this.nearness, required this.angle, required this.matrix});

  final int index;

  /// 1 in front, 0 at the far side.
  final double nearness;
  final double angle;
  final Matrix4 matrix;
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.ring,
    required this.titles,
    required this.posters,
    required this.turn,
    required this.arrival,
    required this.lean,
    required Listenable frame,
    required this.tone,
    required this.bg,
    required this.hovered,
    required this.focused,
  }) : super(repaint: Listenable.merge([turn, arrival, frame]));

  final _Ring ring;
  final List<RingTitle> titles;
  final Map<String, _Poster> posters;
  final Animation<double> turn;
  final Animation<double> arrival;
  final Offset Function() lean;
  final LightTone tone;
  final Color bg;
  final int? hovered;
  final bool focused;

  @override
  void paint(Canvas canvas, Size size) {
    final come = arrival.value;
    // It comes in spinning and slows down.
    final spin = (1 - Curves.easeOutQuart.transform(come)) * -math.min(titles.length, 12) * 0.95;
    final spread = 0.45 + 0.55 * Curves.easeOutCubic.transform(come);
    final front = turn.value.round() % titles.length;
    for (final place in ring.places(turn.value + spin, spread: spread, lean: lean())) {
      final appear = part(come, 0.28 * place.index / titles.length, 0.28 * place.index / titles.length + 0.3);
      if (appear <= 0) continue;
      canvas
        ..save()
        ..transform(place.matrix.storage);
      final isFront = place.index == front;
      if (place.index == hovered || (isFront && focused)) canvas.scale(isFront ? 1.035 : 1.05);
      _paintPoster(canvas, titles[place.index], place, appear, isFront: isFront);
      canvas.restore();
    }
  }

  void _paintPoster(Canvas canvas, RingTitle title, _Place place, double appear, {required bool isFront}) {
    final box = Rect.fromCenter(center: Offset.zero, width: ring.poster.width, height: ring.poster.height);
    final body = RRect.fromRectAndRadius(box, Radius.circular(ring.poster.width * 0.065));
    final facing = math.cos(place.angle);
    // Darker the further away; from behind it is a silhouette of itself.
    final light = facing < 0 ? 0.20 + 0.14 * place.nearness : 0.2 + 0.8 * math.pow(facing, 1.7);
    if (facing > 0.8) {
      final strength = (facing - 0.8) / 0.2 * appear;
      canvas.drawRRect(
        body.shift(const Offset(0, 6)).inflate(4),
        Paint()
          ..color = (title.isLive ? tone.mark : Colors.black).withValues(alpha: (title.isLive ? 0.5 : 0.55) * strength)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, ring.poster.width * 0.11),
      );
    }
    canvas.drawRRect(body, Paint()..color = Color.lerp(bg, const Color(0xFF1B1F26), light)!.withValues(alpha: appear));
    final poster = posters[title.item.globalKey];
    final image = poster?.image;
    if (image != null) {
      final shader = _cover(facing.abs() < 0.72 ? poster?.narrow ?? image : image, box, image.width / image.height);
      final shown = appear * poster!.shown;
      canvas.drawRRect(
        body,
        Paint()
          ..shader = shader
          ..filterQuality = FilterQuality.low
          ..color = Colors.white.withValues(alpha: shown)
          ..colorFilter = ColorFilter.mode(
            Color.from(alpha: 1, red: light * 1.0, green: light * 1.0, blue: light * 1.0),
            BlendMode.modulate,
          ),
      );
      if (facing > 0) _paintReflection(canvas, shader, box, light * shown * 0.34);
    }
    if (facing > 0) {
      // A sheen that runs over it as it turns past the light.
      final at = -math.sin(place.angle) * 2.4;
      canvas.drawRRect(
        body,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment(at - 0.7, -1),
            end: Alignment(at + 0.7, 1),
            colors: [
              Colors.white.withValues(alpha: 0),
              Colors.white.withValues(alpha: 0.16 * facing * appear * (isFront ? 0.5 : 1)),
              Colors.white.withValues(alpha: 0),
            ],
          ).createShader(box),
      );
      if (title.progress case final progress?) {
        final line = Rect.fromLTWH(box.left, box.bottom - 5, box.width, 5);
        canvas
          ..save()
          ..clipRRect(body)
          ..drawRect(line, Paint()..color = Colors.black.withValues(alpha: 0.6 * appear))
          ..drawRect(
            Rect.fromLTWH(line.left, line.top, line.width * progress, line.height),
            Paint()..color = Color.lerp(bg, tone.mark, light)!.withValues(alpha: appear),
          )
          ..restore();
      }
    }
    final rim = isFront && focused
        ? Colors.white
        : place.index == hovered
        ? Colors.white.withValues(alpha: 0.6 * appear)
        : Colors.white.withValues(alpha: 0.13 * light * appear);
    canvas.drawRRect(
      body.deflate(0.75),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = isFront && focused ? 3 : 1.5
        ..color = rim,
    );
  }

  /// [image] all over [box], as if it had the [ratio].
  static ui.ImageShader _cover(ui.Image image, Rect box, double ratio) {
    final drawn = box.width / box.height > ratio
        ? Size(box.width, box.width / ratio)
        : Size(box.height * ratio, box.height);
    final matrix = Matrix4.translationValues(box.center.dx - drawn.width / 2, box.center.dy - drawn.height / 2, 0)
      ..multiply(Matrix4.diagonal3Values(drawn.width / image.width, drawn.height / image.height, 1));
    return ui.ImageShader(image, TileMode.clamp, TileMode.clamp, matrix.storage, filterQuality: FilterQuality.low);
  }

  /// In the floor it stands on, gone a little way down.
  void _paintReflection(Canvas canvas, ui.ImageShader shader, Rect box, double strength) {
    const parts = 6;
    final deep = box.height * 0.30;
    final positions = Float32List((parts + 1) * 4);
    final texture = Float32List((parts + 1) * 4);
    final colors = Int32List((parts + 1) * 2);
    for (var i = 0; i <= parts; i++) {
      final down = i / parts;
      for (var side = 0; side < 2; side++) {
        final at = i * 4 + side * 2;
        final x = side == 0 ? box.left : box.right;
        positions[at] = x;
        positions[at + 1] = box.bottom + 5 + deep * down;
        texture[at] = x;
        texture[at + 1] = box.bottom - deep * down;
        final left = (255 * strength * (1 - down) * (1 - down)).round().clamp(0, 255);
        colors[i * 2 + side] = left << 24 | 0xFFFFFF;
      }
    }
    canvas.drawVertices(
      ui.Vertices.raw(ui.VertexMode.triangleStrip, positions, textureCoordinates: texture, colors: colors),
      BlendMode.modulate,
      Paint()..shader = shader,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      !identical(old.ring, ring) ||
      !listEquals(old.titles, titles) ||
      old.tone != tone ||
      old.hovered != hovered ||
      old.focused != focused ||
      old.bg != bg;
}
