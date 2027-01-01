import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../../media/media_source_info.dart';
import '../../../mpv/mpv.dart';
import '../../../services/scrub_preview_source.dart';
import '../../../theme/aurora.dart';
import '../../../utils/formatters.dart';
import 'scene_flight.dart';
import 'scene_pictures.dart';
import 'scene_wall.dart';

/// The strip of scenes that fills the screen while somebody flies through a
/// film, see [SceneFlight].
///
/// It comes out of the small picture over the timeline. Whoever lets go falls
/// into the scene in the middle: it grows to the size of the film and stays
/// until the film itself is there.
class SceneStrip extends StatefulWidget {
  const SceneStrip({
    super.key,
    required this.flight,
    required this.scenes,
    required this.player,
    required this.chapters,
    this.covers = false,
  });

  final SceneFlight flight;

  /// Null while there are no pictures of the film.
  final ScrubPreviewSource? scenes;
  final Player player;
  final List<MediaChapter> chapters;

  /// The film fills the window, and what doesn't fit is cut off.
  final bool covers;

  @override
  State<SceneStrip> createState() => _SceneStripState();
}

class _SceneStripState extends State<SceneStrip> with SingleTickerProviderStateMixin {
  static const double _comes = 0.34;
  static const double _lands = 0.28;
  static const double _goes = 0.18;

  /// The film says when its new picture is there. Should it not, and not load
  /// either, this is long enough to wait, in seconds.
  static const double _patience = 1.6;
  static const double _mostPatience = 12;

  late final Ticker _ticker = createTicker(_tick);
  final _StripView _view = _StripView();
  ScenePictures? _pictures;
  Duration _last = Duration.zero;
  List<Duration> _shown = const [];
  double _landedFor = 0;
  bool _filmIsThere = false;
  StreamSubscription<void>? _restart;
  bool _still = false;

  SceneFlight get _flight => widget.flight;

  @override
  void initState() {
    super.initState();
    _flight
      ..offer(widget.scenes?.step)
      ..addListener(_onFlight);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
  }

  @override
  void didUpdateWidget(SceneStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.flight != widget.flight) {
      oldWidget.flight
        ..offer(null)
        ..removeListener(_onFlight);
      widget.flight.addListener(_onFlight);
    }
    _flight.offer(widget.scenes?.step);
    if (oldWidget.scenes != widget.scenes && _pictures != null) {
      // Another film, or the same one from another file.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _flight.leave();
        _finish();
      });
    }
  }

  @override
  void dispose() {
    _flight
      ..offer(null)
      ..removeListener(_onFlight);
    unawaited(_restart?.cancel());
    _ticker.dispose();
    _pictures?.dispose();
    _view.dispose();
    super.dispose();
  }

  void _onFlight() {
    if (!mounted) return;
    if (_flight.phase case SceneFlightPhase.landing || SceneFlightPhase.leaving when !_ticker.isActive) {
      return _flight.end();
    }
    switch (_flight.phase) {
      case SceneFlightPhase.flying:
        _begin();
      case SceneFlightPhase.landing:
        _landedFor = 0;
        _filmIsThere = false;
        unawaited(_restart?.cancel());
        _restart = widget.player.streams.playbackRestart.listen((_) => _filmIsThere = true);
      case SceneFlightPhase.leaving || SceneFlightPhase.idle:
        break;
    }
    setState(() {});
  }

  void _begin() {
    final box = context.findRenderObject();
    final scenes = widget.scenes;
    if (scenes == null || box is! RenderBox || !box.hasSize) return;
    unawaited(_restart?.cancel());
    _restart = null;
    final pictures = _pictures ??= ScenePictures(scenes, onArrived: () => _view.changed());
    _shown = const [];
    pictures.show([_flight.timeOf(_flight.motion!.scene)]);
    final aspect = pictures.aspect ?? 16 / 9;
    final origin = _flight.origin;
    _view
      ..flight = _flight
      ..pictures = pictures
      ..wall = SceneWall(size: box.size, bottom: box.globalToLocal(Offset(0, _flight.bottom)).dy, aspect: aspect)
      ..origin = origin == null ? null : box.globalToLocal(origin.topLeft) & origin.size
      ..film = _filmIn(box.size, aspect)
      ..come = _still ? 1 : 0
      ..land = 0
      ..gone = 0;
    _showCards();
    _last = Duration.zero;
    if (!_ticker.isActive) unawaited(_ticker.start());
  }

  Rect _filmIn(Size size, double aspect) {
    final fitted = applyBoxFit(widget.covers ? BoxFit.cover : BoxFit.contain, Size(aspect, 1), size);
    if (!widget.covers) return Alignment.center.inscribe(fitted.destination, Offset.zero & size);
    final wide = math.max(size.width, size.height * aspect);
    return Rect.fromCenter(center: size.center(Offset.zero), width: wide, height: wide / aspect);
  }

  void _tick(Duration elapsed) {
    final seconds = ((elapsed - _last).inMicroseconds / 1e6).clamp(0.0, 0.1);
    _last = elapsed;
    if (seconds == 0) return;
    var changing = _pictures!.advance(seconds);

    if (_view.come < 1) {
      _view.come = math.min(1, _view.come + seconds / _comes);
      changing = true;
    }
    switch (_flight.phase) {
      case SceneFlightPhase.flying:
        if (!_flight.motion!.isStill) {
          _flight.advance(seconds);
          changing = true;
        }
        _showCards();
      case SceneFlightPhase.landing:
        _landedFor += seconds;
        // The strip goes the last bit to the scene while that one grows.
        _flight.motion!.advance(seconds);
        _showCards();
        if (_view.land < 1) _view.land = _still ? 1 : math.min(1, _view.land + seconds / _lands);
        final film = widget.player.state;
        // The press that began the drag moved the film too, and may tell late.
        final isThere = _filmIsThere && (film.position - _flight.scene.value).abs() < const Duration(seconds: 20);
        final waited = _landedFor > _mostPatience || (_landedFor > _patience && !film.buffering);
        if (_view.land > 0.85 && (isThere || waited)) _view.gone += seconds / _goes;
        changing = true;
      case SceneFlightPhase.leaving:
        _view.gone += seconds / _goes;
        changing = true;
      case SceneFlightPhase.idle:
        return _finish();
    }
    if (_view.gone >= 1) return _finish();
    _flight.cover.value = _view.come * (1 - _view.land) * (1 - _view.gone);
    if (changing) _view.changed();
  }

  void _showCards() {
    final shown = [for (final card in _flight.motion!.cards(_view.wall!.reaches)) _flight.timeOf(card.scene)];
    if (listEquals(shown, _shown)) return;
    _shown = shown;
    _pictures!.show(shown);
  }

  void _finish() {
    _ticker.stop();
    unawaited(_restart?.cancel());
    _restart = null;
    _view.clear();
    _pictures?.dispose();
    _pictures = null;
    _flight
      ..cover.value = 0
      ..end();
  }

  @override
  Widget build(BuildContext context) {
    final wall = _view.wall;
    if (_flight.phase == SceneFlightPhase.idle || wall == null) return const SizedBox.expand();
    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(child: CustomPaint(painter: _StripPainter(_view))),
          Positioned(
            left: 16,
            right: 16,
            top: wall.centre.bottom + 18,
            child: ListenableBuilder(
              listenable: _view,
              builder: (context, label) => Opacity(opacity: _view.label, child: label),
              child: _SceneLabel(scene: _flight.scene, chapters: widget.chapters, width: wall.centre.width),
            ),
          ),
        ],
      ),
    );
  }
}

/// When the scene in the middle is, and the name of its chapter.
class _SceneLabel extends StatelessWidget {
  const _SceneLabel({required this.scene, required this.chapters, required this.width});

  final ValueNotifier<Duration> scene;
  final List<MediaChapter> chapters;
  final double width;

  String? _chapterAt(Duration time) {
    String? name;
    for (final chapter in chapters) {
      if (chapter.startTime > time) break;
      name = chapter.title;
    }
    return name == null || name.trim().isEmpty ? null : name;
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: scene,
    builder: (context, time, _) {
      final chapter = _chapterAt(time);
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            formatDurationTimestamp(time),
            maxLines: 1,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 20,
              height: 1.1,
              fontWeight: FontWeight.w600,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          if (chapter != null)
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: width),
                child: Text(
                  chapter,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Color(0xB3FFFFFF), fontSize: 13, height: 1.2),
                ),
              ),
            ),
        ],
      );
    },
  );
}

/// What the painter needs to know, kept out of the widget tree: it changes
/// with every picture the screen shows.
class _StripView extends ChangeNotifier {
  SceneFlight? flight;
  ScenePictures? pictures;
  SceneWall? wall;
  Rect? origin;
  Rect film = Rect.zero;

  /// From the small picture over the timeline to the strip, 0 to 1.
  double come = 0;

  /// From the strip into the scene in the middle.
  double land = 0;

  /// From there to the film.
  double gone = 0;

  /// What is written below the scene is there while the strip is.
  double get label => ((come - 0.5) * 2).clamp(0.0, 1.0) * (1 - land * 4).clamp(0.0, 1.0) * (1 - gone.clamp(0.0, 1.0));

  void changed() => notifyListeners();

  void clear() {
    flight = null;
    pictures = null;
    wall = null;
    origin = null;
  }
}

class _StripPainter extends CustomPainter {
  _StripPainter(this.view) : super(repaint: view);

  final _StripView view;

  static const Color _ground = Color(0xFF020408);
  static const Color _empty = Color(0xFF12161D);

  @override
  void paint(Canvas canvas, Size size) {
    final wall = view.wall;
    final motion = view.flight?.motion;
    final pictures = view.pictures;
    if (wall == null || motion == null || pictures == null) return;
    final flight = view.flight!;
    final come = Curves.easeOutCubic.transform(view.come);
    final land = Curves.easeInOutCubic.transform(view.land);
    final there = 1 - Curves.easeOut.transform(view.gone.clamp(0, 1));

    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = _ground.withValues(alpha: there * ui.lerpDouble(0.95 * come, 1, land)!),
    );

    final cards = motion.cards(wall.reaches).toList();
    _paintLight(canvas, size, cards, there * come * (1 - land));

    // All of it comes out of the small picture, and in the end goes past
    // whoever falls into the scene in the middle.
    final centre = wall.centre;
    final origin = view.origin ?? Rect.fromCenter(center: centre.center, width: centre.width * 0.8, height: 1);
    final middle = Offset.lerp(Offset.lerp(origin.center, centre.center, come), view.film.center, land)!;
    final scale = ui.lerpDouble(
      ui.lerpDouble(origin.width / centre.width, 1, come),
      view.film.width / centre.width,
      land,
    )!;
    canvas
      ..save()
      ..translate(middle.dx, middle.dy)
      ..scale(scale);

    final from = motion.sceneAt(flight.placeOf(flight.from));
    for (final card in cards.reversed) {
      // How much it is the one in the middle.
      final near = Curves.easeInOut.transform((1 - card.at.abs()).clamp(0, 1));
      final isMiddle = card == cards.first;
      final isChosen = card.scene == motion.scene;
      // One that opens or closes is seen through at first.
      final open = isMiddle ? ui.lerpDouble(card.width, 1, land)! : card.width;
      final alpha =
          there *
          (isMiddle ? 1 : come * (1 - view.land * 1.4).clamp(0.0, 1.0)) *
          Curves.easeOut.transform((open * 2).clamp(0.0, 1.0));
      if (alpha <= 0 || open <= 0.01) continue;
      canvas
        ..save()
        ..transform(wall.turn(card.at))
        ..scale(ui.lerpDouble(1, SceneWall.lift, near)!);
      final away = (wall.across(card.at).abs() / (wall.size.width / 2)).clamp(0.0, 1.0);
      _paintCard(
        canvas,
        size: wall.card,
        open: open,
        picture: pictures.of(flight.timeOf(card.scene)),
        light: ui.lerpDouble(ui.lerpDouble(0.8, 0.4, away), 1, isMiddle ? math.max(near, land) : near)!,
        alpha: alpha,
        near: near,
        rim: isChosen ? near : 0,
        land: isMiddle ? land : 0,
        isFrom: card.scene == from,
      );
      canvas.restore();
    }
    canvas.restore();
  }

  /// The scene in the middle lights up the room.
  void _paintLight(Canvas canvas, Size size, List<({int scene, double at, double width})> cards, double strength) {
    if (strength <= 0) return;
    for (final card in cards.take(3)) {
      final share = (1 - card.at.abs()) * card.width;
      if (share <= 0) continue;
      final light = view.pictures!.lightOf(view.flight!.timeOf(card.scene));
      if (light == null) continue;
      canvas.drawImageRect(
        light,
        // Its outermost dots have no neighbours to blend into.
        const Rect.fromLTRB(1, 1, 11, 6),
        Offset.zero & size,
        Paint()
          ..color = Colors.white.withValues(alpha: 0.42 * share * strength)
          ..colorFilter = _vivid
          ..filterQuality = FilterQuality.high,
      );
    }
    // Most of it stays dark.
    final middle = view.wall!.middle.dy / size.height;
    final reach = math.min(0.5, view.wall!.card.height * 1.5 / size.height);
    final dark = _ground.withValues(alpha: strength);
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [dark, _ground.withValues(alpha: 0), dark],
          stops: [math.max(0, middle - reach), middle, math.min(1, middle + reach)],
        ).createShader(Offset.zero & size),
    );
  }

  /// Grey light would only look like fog.
  static const ColorFilter _vivid = ColorFilter.matrix(<double>[
    1.63, -0.57, -0.06, 0, 0, //
    -0.17, 1.23, -0.06, 0, 0, //
    -0.17, -0.57, 1.74, 0, 0, //
    0, 0, 0, 1, 0,
  ]);

  void _paintCard(
    Canvas canvas, {
    required Size size,
    required double open,
    required ScenePicture? picture,
    required double light,
    required double alpha,
    required double near,
    required double rim,
    required double land,
    required bool isFrom,
  }) {
    final whole = Rect.fromCenter(center: Offset.zero, width: size.width, height: size.height);
    final corner = Radius.circular(10 * (1 - land));
    final shape = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset.zero, width: size.width * open, height: size.height),
      corner,
    );
    final dim = ColorFilter.mode(Color.from(alpha: 1, red: light, green: light, blue: light), BlendMode.modulate);
    if (near > 0 && land < 1) {
      canvas.drawRRect(
        shape.shift(const Offset(0, 8)),
        Paint()
          ..color = Colors.black.withValues(alpha: 0.7 * near * alpha * (1 - land))
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 20),
      );
    }
    if (picture == null || picture.shown < 1) {
      canvas.drawRRect(
        shape,
        Paint()
          ..color = _empty.withValues(alpha: alpha)
          ..colorFilter = dim,
      );
    }
    if (picture != null) {
      final image = picture.image;
      final part = picture.part;
      // Its neighbours on the sheet would shine through at the edges.
      final source = Rect.fromLTRB(
        part.left * image.width,
        part.top * image.height,
        part.right * image.width,
        part.bottom * image.height,
      ).deflate(1);
      final x = whole.width / source.width;
      final y = whole.height / source.height;
      final shader = ui.ImageShader(
        image,
        TileMode.clamp,
        TileMode.clamp,
        (Matrix4.identity()
              ..setEntry(0, 0, x)
              ..setEntry(1, 1, y)
              ..setEntry(0, 3, whole.left - source.left * x)
              ..setEntry(1, 3, whole.top - source.top * y))
            .storage,
        filterQuality: near > 0 ? FilterQuality.high : FilterQuality.medium,
      );
      canvas.drawRRect(
        shape,
        Paint()
          ..color = Colors.white.withValues(alpha: alpha * picture.shown)
          ..shader = shader
          ..colorFilter = dim,
      );
      shader.dispose();
    }
    if (rim > 0 && land < 1) {
      canvas.drawRRect(
        shape.inflate(0.5),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = Colors.white.withValues(alpha: 0.9 * rim * (1 - land) * alpha),
      );
    }
    // Where the film was.
    if (isFrom && land < 1) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: whole.bottomCenter + const Offset(0, 8), width: 30 * open, height: 3),
          const Radius.circular(1.5),
        ),
        Paint()..color = activeBlue.withValues(alpha: alpha * (1 - land)),
      );
    }
  }

  @override
  bool shouldRepaint(_StripPainter old) => old.view != view;
}
