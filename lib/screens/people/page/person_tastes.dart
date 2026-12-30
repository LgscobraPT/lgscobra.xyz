import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../../i18n/server_names.dart';
import '../../../i18n/strings.g.dart';
import '../../../theme/mono_tokens.dart';
import 'person_clock.dart';
import 'person_light.dart';
import 'reveal.dart';

/// What someone watches most, as balls that fall in and find their place: the
/// more hours, the larger. They can be thrown about.
class PersonTastes extends StatefulWidget {
  const PersonTastes({super.key, required this.genres, required this.tone, this.height = 320});

  /// Most watched first.
  final List<({String name, Duration watched})> genres;
  final LightTone tone;
  final double height;

  @override
  State<PersonTastes> createState() => _PersonTastesState();
}

class _PersonTastesState extends State<PersonTastes> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  final ValueNotifier<int> _frame = ValueNotifier(0);
  BallRoom? _room;
  Duration _last = Duration.zero;
  ScrollPosition? _position;
  int? _held;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final position = Scrollable.maybeOf(context)?.position;
    if (position != _position) {
      _position?.removeListener(_look);
      _position = position?..addListener(_look);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _look());
  }

  @override
  void didUpdateWidget(PersonTastes old) {
    super.didUpdateWidget(old);
    if (old.genres.length != widget.genres.length) _room = null;
  }

  @override
  void dispose() {
    _position?.removeListener(_look);
    _ticker.dispose();
    _frame.dispose();
    super.dispose();
  }

  void _look() {
    final room = _room;
    if (!mounted || room == null || room.isOpen || !isInView(context, margin: widget.height * 0.35)) return;
    room.isOpen = true;
    _wake();
  }

  void _wake() {
    if (_ticker.isActive || !mounted) return;
    _last = Duration.zero;
    _ticker.start();
  }

  void _tick(Duration elapsed) {
    final passed = (elapsed - _last).inMicroseconds / Duration.microsecondsPerSecond;
    _last = elapsed;
    final room = _room;
    if (room == null) return _ticker.stop();
    room.move(math.min(passed, 0.05));
    _frame.value++;
    if (room.isAtRest) _ticker.stop();
  }

  BallRoom _roomFor(Size size) {
    final known = _room;
    if (known != null && known.size == size) return known;
    final most = widget.genres.fold(1, (most, genre) => math.max(most, genre.watched.inSeconds));
    // Together they fill a good half of the room.
    final areas = [for (final genre in widget.genres) math.max(0.13, genre.watched.inSeconds / most)];
    final sum = areas.fold(0.0, (sum, area) => sum + area);
    final largest = math.min(math.sqrt(size.width * size.height * 0.56 / (math.pi * sum)), size.height * 0.33);
    final room = BallRoom.fitting(size, [for (final area in areas) math.max(27, largest * math.sqrt(area))]);
    if (!canMove(context)) {
      room
        ..isOpen = true
        ..settle();
    } else if (known?.isOpen ?? false) {
      room.isOpen = true;
      _wake();
    }
    return _room = room;
  }

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final onLight = widget.tone.mark.computeLuminance() > 0.32 ? const Color(0xFF07090C) : Colors.white;
    return SizedBox(
      height: widget.height,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final room = _roomFor(Size(constraints.maxWidth, widget.height));
          return Semantics(
            label: [
              t.people.genres,
              for (final genre in widget.genres)
                '${serverNameInAppLanguage(genre.name)}: ${hoursInWords(genre.watched)}',
            ].join(', '),
            excludeSemantics: true,
            child: Listener(
              onPointerDown: (event) => _held = room.at(event.localPosition),
              onPointerMove: (event) {
                if (_held case final held?) {
                  room.drag(held, event.localPosition);
                  _wake();
                }
              },
              onPointerUp: (_) => _letGo(),
              onPointerCancel: (_) => _letGo(),
              child: GestureDetector(
                // Keeps the page from scrolling away under a ball.
                onHorizontalDragStart: (_) {},
                child: ClipRect(
                  child: Flow(
                    delegate: _RoomDelegate(room, _frame),
                    clipBehavior: Clip.none,
                    children: [
                      for (final (i, genre) in widget.genres.indexed)
                        _Ball(
                          name: serverNameInAppLanguage(genre.name),
                          hours: hoursInWords(genre.watched),
                          radius: room.radii[i],
                          color: Color.lerp(
                            Color.alphaBlend(widget.tone.dim.withValues(alpha: 0.30), tk.bg),
                            widget.tone.mark,
                            math.pow(1 - i / math.max(1, widget.genres.length), 2.2).toDouble(),
                          )!,
                          ink: i == 0 ? onLight : tk.text,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  void _letGo() {
    if (_held case final held?) {
      _room?.release(held);
      _wake();
    }
    _held = null;
  }
}

class _Ball extends StatelessWidget {
  const _Ball({required this.name, required this.hours, required this.radius, required this.color, required this.ink});

  final String name;
  final String hours;
  final double radius;
  final Color color;
  final Color ink;

  @override
  Widget build(BuildContext context) => Container(
    width: radius * 2,
    height: radius * 2,
    padding: EdgeInsets.all(radius * 0.17),
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      gradient: RadialGradient(
        center: const Alignment(-0.35, -0.5),
        radius: 1.05,
        colors: [Color.lerp(color, Colors.white, 0.16)!, color, Color.lerp(color, Colors.black, 0.22)!],
        stops: const [0, 0.5, 1],
      ),
    ),
    alignment: Alignment.center,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            name,
            style: TextStyle(
              color: ink,
              fontSize: (radius * 0.27).clamp(12.5, 25),
              height: 1.15,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.2,
            ),
          ),
        ),
        if (radius > 40)
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              hours,
              style: TextStyle(
                color: ink.withValues(alpha: 0.78),
                fontSize: (radius * 0.175).clamp(11.5, 16),
                height: 1.3,
              ),
            ),
          ),
      ],
    ),
  );
}

class _RoomDelegate extends FlowDelegate {
  _RoomDelegate(this.room, Listenable frame) : super(repaint: frame);

  final BallRoom room;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) => const BoxConstraints();

  @override
  void paintChildren(FlowPaintingContext context) {
    if (!room.isOpen) return;
    for (var i = 0; i < context.childCount; i++) {
      final at = room.places[i] - Offset(room.radii[i], room.radii[i]);
      context.paintChild(i, transform: Matrix4.translationValues(at.dx, at.dy, 0));
    }
  }

  @override
  bool shouldRepaint(_RoomDelegate old) => old.room != room;
}

/// Balls that are drawn to the middle of a room and push each other away.
class BallRoom {
  BallRoom(this.size, this.radii)
    : places = [
        // Above the room, one after another, to both sides of the middle.
        for (final (i, radius) in radii.indexed)
          Offset(size.width * (0.5 + (i.isEven ? 1 : -1) * 0.06 * ((i + 1) % 5)), -radius - i * size.height * 0.24),
      ],
      _speeds = List.filled(radii.length, Offset.zero);

  /// With balls of these [radii], or smaller ones where they would pile up
  /// through the ceiling or be pressed into each other.
  factory BallRoom.fitting(Size size, List<double> radii) {
    var fitting = radii;
    for (var i = 0; i < 12; i++) {
      final trial = BallRoom(size, fitting)
        ..isOpen = true
        ..settle();
      var pressed = 0.0;
      for (final (a, place) in trial.places.indexed) {
        pressed = math.max(pressed, fitting[a] - place.dy);
        for (var b = a + 1; b < trial.places.length; b++) {
          pressed = math.max(pressed, fitting[a] + fitting[b] - (trial.places[b] - place).distance);
        }
      }
      if (pressed < 0.5) break;
      fitting = [for (final radius in fitting) radius * 0.93];
    }
    return BallRoom(size, fitting);
  }

  final Size size;
  final List<double> radii;
  final List<Offset> places;
  final List<Offset> _speeds;

  /// Whether they may fall.
  bool isOpen = false;
  int? _held;
  Offset _hand = Offset.zero;

  /// Since they were let go, in seconds, and where they were at the last look.
  double _free = 0;
  double _looked = 0;
  List<Offset> _were = const [];
  bool _still = false;

  bool get isAtRest => _still && _held == null;

  /// Whether they stay where they are is told by where they were a moment ago:
  /// pressed against each other they never lose all of their speed.
  void _look() {
    if (_free - _looked < 0.3) return;
    _looked = _free;
    var furthest = double.infinity;
    if (_were.length == places.length) {
      furthest = 0;
      for (final (i, place) in places.indexed) {
        furthest = math.max(furthest, (place - _were[i]).distance);
      }
    }
    _were = [...places];
    _still = furthest < 0.8 || _free > 5;
  }

  void _stir() {
    _free = 0;
    _looked = 0;
    _were = const [];
    _still = false;
  }

  static const _tick = 1 / 120;
  static const _pull = 13.0;
  double _left = 0;

  void move(double seconds) {
    if (!isOpen) return;
    _left += seconds;
    while (_left >= _tick) {
      _left -= _tick;
      _step();
    }
  }

  /// Where they end up, at once.
  void settle() {
    for (var i = 0; i < 1800 && !isAtRest; i++) {
      _step();
    }
  }

  void _step() {
    final middle = size.center(Offset.zero);
    // They tire, or some would tremble on.
    final keep = lerpDouble(0.982, 0.86, ((_free - 1.5) / 2.5).clamp(0, 1))!;
    // A wide room is filled to its sides rather than to a heap.
    final sideways = size.width <= size.height ? _pull : _pull * math.pow(size.height / size.width, 1.5);
    for (var i = 0; i < places.length; i++) {
      if (i == _held) {
        final pull = (_hand - places[i]) * 14;
        _speeds[i] = Offset.lerp(_speeds[i], pull, 0.35)!;
      } else {
        final pull = Offset((middle.dx - places[i].dx) * sideways, (middle.dy - places[i].dy) * _pull);
        _speeds[i] = (_speeds[i] + pull * _tick) * keep;
      }
      places[i] += _speeds[i] * _tick;
    }
    for (var round = 0; round < 3; round++) {
      for (var a = 0; a < places.length; a++) {
        for (var b = a + 1; b < places.length; b++) {
          final way = places[b] - places[a];
          final apart = way.distance;
          final least = radii[a] + radii[b] + 5;
          if (apart >= least) continue;
          final along = apart < 0.01 ? const Offset(1, 0) : way / apart;
          final heavyA = radii[a] * radii[a];
          final heavyB = radii[b] * radii[b];
          final share = heavyB / (heavyA + heavyB);
          final push = along * (least - apart) * 0.6;
          places[a] -= push * share;
          places[b] += push * (1 - share);
          final closing = (_speeds[b].dx - _speeds[a].dx) * along.dx + (_speeds[b].dy - _speeds[a].dy) * along.dy;
          if (closing < 0) {
            final bounce = along * closing * 1.3;
            _speeds[a] += bounce * share;
            _speeds[b] -= bounce * (1 - share);
          }
        }
      }
      for (var i = 0; i < places.length; i++) {
        final r = radii[i];
        final x = places[i].dx.clamp(r, math.max(r, size.width - r));
        // They come from above, so there is no ceiling until they are in.
        final y = math.min(places[i].dy, size.height - r);
        final isIn = places[i].dy > r || _free > 2;
        final inside = Offset(x.toDouble(), isIn ? math.max(r, y) : y);
        if (inside != places[i]) {
          _speeds[i] = Offset(
            inside.dx == places[i].dx ? _speeds[i].dx : -_speeds[i].dx * 0.3,
            inside.dy == places[i].dy ? _speeds[i].dy : -_speeds[i].dy * 0.3,
          );
          places[i] = inside;
        }
      }
    }
    _free += _tick;
    _look();
  }

  int? at(Offset point) {
    for (var i = 0; i < places.length; i++) {
      if ((places[i] - point).distance <= radii[i]) return i;
    }
    return null;
  }

  void drag(int ball, Offset to) {
    _held = ball;
    _hand = to;
    _stir();
  }

  void release(int ball) {
    _held = null;
    _stir();
    _speeds[ball] = Offset(
      lerpDouble(0, _speeds[ball].dx, 0.9)!.clamp(-2400, 2400),
      lerpDouble(0, _speeds[ball].dy, 0.9)!.clamp(-2400, 2400),
    );
  }
}
