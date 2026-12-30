import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../media/media_item.dart';
import '../../../media/media_kind.dart';
import '../../../media/media_server_client.dart';
import '../../../mpv/mpv.dart';
import '../../../services/film_scenes/film_scene.dart';
import '../../rasterized_gradient.dart';
import '../player_chrome_controller.dart';
import 'pause_arriving.dart';
import 'pause_cast_panel.dart';
import 'pause_extras.dart';
import 'pause_layout.dart';
import 'pause_picture.dart';
import 'pause_scenes.dart';
import 'pause_screen_controller.dart';
import 'pause_screen_scope.dart';
import 'pause_time.dart';

/// The player with its pause screen: the last scenes, the time, and who is in
/// the film.
///
/// The film's own picture stays where it is, whole and in full size. It could
/// only be moved as often as the film shows a new picture, 24 times a second,
/// and that looks rough. A frame closes in on it instead, and everything else
/// is drawn over it at the speed of the screen.
///
/// [child] is the video with the player's buttons.
class PauseScreenHost extends StatefulWidget {
  const PauseScreenHost({
    super.key,
    required this.controller,
    required this.chrome,
    required this.player,
    required this.item,
    required this.client,
    required this.scenes,
    required this.following,
    required this.fills,
    required this.touch,
    required this.onJump,
    required this.child,
  });

  final PauseScreenController controller;
  final PlayerChromeController chrome;
  final Player player;
  final MediaItem item;
  final MediaServerClient? client;

  /// The scenes kept of this film so far, in order of time.
  final List<FilmScene> Function() scenes;

  /// How long each of the next episodes is.
  final List<Duration> following;

  /// The picture is cropped, stretched or zoomed to cover the window.
  final bool fills;

  /// A phone's or tablet's controls.
  final bool touch;

  /// Goes to a moment of the film and plays on from there. Null for somebody
  /// who may not.
  final ValueChanged<Duration>? onJump;
  final Widget child;

  @override
  State<PauseScreenHost> createState() => _PauseScreenHostState();
}

class _PauseScreenHostState extends State<PauseScreenHost> with TickerProviderStateMixin {
  static const Duration _in = Duration(milliseconds: 720);
  static const Duration _out = Duration(milliseconds: 220);

  /// What the player itself keeps free of subtitles at the bottom.
  static const double _keptFree = 180;

  /// How far ahead of a pause the pictures for it are decoded.
  static const Duration _ahead = Duration(seconds: 4);

  /// Things come in one after the other, and go all at once.
  late final AnimationController _arrival = AnimationController(vsync: this, duration: _in);
  late final AnimationController _stay = AnimationController(vsync: this, value: 1, duration: _out)
    ..addStatusListener((status) {
      if (status == AnimationStatus.dismissed && !_screen.isComing) _finish();
    });
  late final CurvedAnimation _early = CurvedAnimation(parent: _arrival, curve: const Interval(0, 0.2));
  late final AnimationController _castMotion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
    reverseDuration: const Duration(milliseconds: 220),
  );
  late final CurvedAnimation _makingRoom = CurvedAnimation(parent: _castMotion, curve: const Interval(0, 0.5));
  late final Animation<double> _besideCast = ReverseAnimation(_makingRoom);
  late final Animation<double> _endTimeGone = AnimationMin(_early, _stay);
  late PausePicture _picture = PausePicture(widget.player);
  List<StreamSubscription<Object?>> _subscriptions = const [];
  Timer? _jumpTimer;
  Duration? _readyAt;

  /// Where things go while it is up or on its way. Null while the player is
  /// as it always was.
  PauseLayout? _layout;
  Size _size = Size.zero;
  double? _aspect;
  bool _asking = false;

  /// Where the film stands, and what is kept of it.
  Duration _at = Duration.zero;
  List<FilmScene> _kept = const [];

  /// The scene that was chosen, on its way to being the film again, and the
  /// place of the film's picture.
  ({ChosenScene chosen, Rect film})? _dive;

  PauseScreenController get _screen => widget.controller;

  @override
  void initState() {
    super.initState();
    _screen.addListener(_onScreenChanged);
    widget.chrome.addListener(_onChromeChanged);
    _listenToPlayer();
  }

  @override
  void didUpdateWidget(PauseScreenHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onScreenChanged);
      _screen.addListener(_onScreenChanged);
    }
    if (oldWidget.chrome != widget.chrome) {
      oldWidget.chrome.removeListener(_onChromeChanged);
      widget.chrome.addListener(_onChromeChanged);
    }
    if (oldWidget.player != widget.player) {
      _picture = PausePicture(widget.player);
      _aspect = null;
      _dive = null;
      _listenToPlayer();
    }
    if (oldWidget.fills != widget.fills || oldWidget.touch != widget.touch) _followAfterBuild();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.disableAnimationsOf(context);
    _arrival.duration = still ? Duration.zero : _in;
    _stay.duration = still ? Duration.zero : _out;
  }

  @override
  void dispose() {
    _screen.removeListener(_onScreenChanged);
    widget.chrome.removeListener(_onChromeChanged);
    _stopListening();
    _jumpTimer?.cancel();
    _early.dispose();
    _arrival.dispose();
    _stay.dispose();
    _makingRoom.dispose();
    _castMotion.dispose();
    super.dispose();
  }

  void _stopListening() {
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
  }

  void _listenToPlayer() {
    _stopListening();
    final streams = widget.player.streams;
    _subscriptions = [streams.playheadJump.listen((_) => _onJump()), streams.position.listen(_haveReady)];
  }

  /// Somebody looks through the film while it is paused.
  void _onJump() {
    _jumpTimer?.cancel();
    if (!_screen.isComing) return;
    _jumpTimer = Timer(const Duration(milliseconds: 260), () {
      if (mounted && _screen.isComing) setState(_look);
    });
  }

  /// Decodes the pictures that a pause would show, so that they are there from
  /// its first frame on.
  void _haveReady(Duration position) {
    final last = _readyAt;
    if (_layout != null || (last != null && (position - last).abs() < _ahead)) return;
    final kept = widget.scenes();
    if (kept.isEmpty) return;
    _readyAt = position;
    for (final scene in PauseScenes.candidates(position + _ahead, kept, cameFrom: _screen.cameFrom)) {
      unawaited(precacheImage(scene.picture, context, onError: (_, _) {}));
    }
  }

  void _look() {
    _at = widget.player.state.position;
    _kept = widget.scenes();
    _reserve();
  }

  void _onScreenChanged() {
    if (!mounted) return;
    if (_screen.isComing) {
      if (_layout == null) {
        unawaited(_prepare());
      } else {
        if (_stay.status == AnimationStatus.reverse) {
          // It was still leaving; the film can stand elsewhere by now.
          _dive = null;
          _look();
        }
        unawaited(_stay.forward());
        if (_screen.isOpen) unawaited(_arrival.forward());
      }
    } else if (_layout != null) {
      // Left alone it would fall to the way out of the film.
      if (_hasFocus) _giveBackFocus();
      if (_arrival.value == 0) {
        _finish();
      } else {
        unawaited(_stay.reverse());
      }
    }
    unawaited(_screen.castShown ? _castMotion.forward() : _castMotion.reverse());
    _holdButtons();
    setState(() {});
  }

  void _onChromeChanged() {
    if (!mounted) return;
    // Until then subtitles stay where they are, or they would move twice.
    if (!widget.chrome.controlsVisible && !_screen.isComing) _screen.covered.value = 0;
    if (_layout == null || _layout!.arrangement == PauseArrangement.wide) return;
    _keepSubtitlesInside();
    setState(() {});
  }

  /// On a computer the buttons stay as long as the pause screen is up. On a
  /// phone it comes and goes with them, but not while somebody looks through
  /// the cast.
  void _holdButtons() {
    final wide = _layout?.arrangement == PauseArrangement.wide;
    if (_screen.isOpen && _layout != null && (wide || _screen.castShown)) {
      widget.chrome.hold(PlayerChromeHold.pauseScreen);
    } else {
      widget.chrome.release(PlayerChromeHold.pauseScreen);
    }
  }

  /// Puts everything in its place, unseen, while the pause is still young: the
  /// pictures are there then when it opens.
  Future<void> _prepare() async {
    if (_asking) return;
    _asking = true;
    try {
      _aspect = await _picture.aspect() ?? _aspect;
    } finally {
      _asking = false;
    }
    if (!mounted || !_screen.isComing) return;
    final layout = _resolve();
    if (layout == null) return;
    setState(() {
      _layout = layout;
      _dive = null;
      _look();
    });
    _holdButtons();
    _keepSubtitlesInside();
    if (_screen.isOpen) unawaited(_arrival.forward());
  }

  PauseLayout? _resolve() => PauseLayout.resolve(
    size: _size,
    padding: MediaQuery.paddingOf(context),
    aspect: _aspect ?? 16 / 9,
    fills: widget.fills || _aspect == null,
    touch: widget.touch,
  );

  /// Tells how far up the scenes reach, for subtitles and the skip button.
  void _reserve() {
    final layout = _layout;
    if (layout == null || layout.arrangement != PauseArrangement.wide) return;
    final any = PauseScenes.hasAny(_at, _kept, cameFrom: _screen.cameFrom);
    final top = any ? layout.scenesTop(_size.height) : _size.height;
    _screen.covered.value = math.max(0, _size.height - top + 16 - _keptFree);
  }

  void _followAfterBuild() => WidgetsBinding.instance.addPostFrameCallback((_) => _follow());

  /// The window, or how the picture fits it, changed while it is up.
  void _follow() {
    if (!mounted) return;
    if (_layout == null) {
      // It may have been too small a moment ago.
      if (_screen.isComing) unawaited(_prepare());
      return;
    }
    final layout = _resolve();
    if (layout == null) return _finish();
    if (layout != _layout) setState(() => _layout = layout);
    _reserve();
    _holdButtons();
    _keepSubtitlesInside();
  }

  void _keepSubtitlesInside() => _picture.keepSubtitlesInside(
    _layout?.arrangement == PauseArrangement.below && widget.chrome.controlsVisible && _screen.isComing,
  );

  void _finish() {
    if (_layout == null) return;
    setState(() => _layout = null);
    _arrival.value = 0;
    _stay.value = 1;
    _castMotion.value = 0;
    if (!widget.chrome.controlsVisible) _screen.covered.value = 0;
    _holdButtons();
    _keepSubtitlesInside();
  }

  void _choose(ChosenScene chosen) {
    final jump = widget.onJump;
    final film = _layout?.picture;
    if (jump == null || film == null || !_screen.isOpen) return;
    final box = context.findRenderObject()! as RenderBox;
    final origin = box.globalToLocal(chosen.place.topLeft);
    _screen.leaveFor(chosen.time, position: _at);
    setState(
      () => _dive = (
        chosen: (scene: chosen.scene, frame: chosen.frame, time: chosen.time, place: origin & chosen.place.size),
        film: film,
      ),
    );
    jump(chosen.time);
  }

  /// Whether a remote or keyboard stands on something of the pause screen.
  bool get _hasFocus =>
      FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<_PausePart>() != null;

  void _giveBackFocus() => widget.chrome.show(focusPlayPause: true);

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (_size != constraints.biggest) {
          _size = constraints.biggest;
          if (_layout != null) _layout = _resolve() ?? _layout;
          _followAfterBuild();
        }
        final layout = _layout;
        final wide = layout?.arrangement == PauseArrangement.wide;
        final shown = layout != null && (wide || widget.chrome.controlsVisible);
        return Stack(
          fit: StackFit.expand,
          children: [
            if (layout != null)
              Positioned.fill(
                key: const ValueKey('surroundings'),
                child: IgnorePointer(
                  child: AnimatedOpacity(
                    opacity: shown ? 1 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: _Surroundings(layout: layout, arrival: _arrival, stay: _stay, castArrival: _castMotion),
                  ),
                ),
              ),
            if (_dive case final dive?)
              Positioned.fill(
                key: const ValueKey('dive'),
                child: IgnorePointer(
                  child: _Dive(
                    key: ValueKey(dive.chosen.time),
                    chosen: dive.chosen,
                    film: dive.film,
                    player: widget.player,
                    onDone: () {
                      if (mounted && _dive == dive) setState(() => _dive = null);
                    },
                  ),
                ),
              ),
            Positioned.fill(
              key: const ValueKey('player'),
              child: PauseScreenScope(
                endTimeGone: wide ? _endTimeGone : null,
                scenes: wide ? _aside(_buildScenes(layout!)) : null,
                extras: wide ? _aside(_buildExtras(closes: true)) : null,
                child: widget.child,
              ),
            ),
            if (layout != null) ...[
              if (wide)
                Positioned(
                  key: const ValueKey('time'),
                  left: layout.time.left,
                  top: layout.time.top,
                  width: layout.time.width,
                  child: _overVideo(
                    shown: shown,
                    child: _aside(_buildTime(layout), towards: const Offset(0, -14)),
                  ),
                )
              else
                ..._buildForPhone(layout, shown: shown),
              Positioned.fromRect(
                key: const ValueKey('cast'),
                rect: layout.cast,
                child: _buildCast(shown: shown),
              ),
            ],
          ],
        );
      },
    );
  }

  List<Widget> _buildForPhone(PauseLayout layout, {required bool shown}) {
    final below = layout.arrangement == PauseArrangement.below;
    return [
      Positioned.fromRect(
        key: const ValueKey('scenes'),
        rect: layout.scenes,
        child: _overVideo(shown: shown, child: _aside(_buildScenes(layout))),
      ),
      Positioned.fromRect(
        key: const ValueKey('time'),
        rect: layout.time,
        child: _overVideo(
          shown: shown,
          child: _aside(
            Row(
              crossAxisAlignment: below ? CrossAxisAlignment.start : CrossAxisAlignment.center,
              children: [
                Expanded(child: _buildTime(layout)),
                SizedBox(width: below ? 12 : 24),
                _buildExtras(closes: false, words: layout.time.width > 800),
              ],
            ),
            towards: Offset(0, below ? 14 : -14),
          ),
        ),
      ),
    ];
  }

  /// Something that makes room for the cast, and leaves [towards] an edge.
  Widget _aside(Widget child, {Offset towards = const Offset(0, 14)}) => IgnorePointer(
    ignoring: _screen.castShown || !_screen.isOpen,
    child: ExcludeFocus(
      excluding: _screen.castShown || !_screen.isOpen,
      child: PauseLeaving(
        stay: _stay,
        towards: towards,
        child: FadeTransition(
          opacity: _besideCast,
          child: _PausePart(child: child),
        ),
      ),
    ),
  );

  Widget _buildScenes(PauseLayout layout) {
    final wide = layout.arrangement == PauseArrangement.wide;
    return Material(
      type: MaterialType.transparency,
      child: PauseScenes(
        controller: _screen,
        at: _at,
        kept: _kept,
        cardOf: layout.cardOf,
        arrival: _arrival,
        onChoose: widget.onJump == null ? null : _choose,
        onLeave: _giveBackFocus,
        scrolls: !wide,
        wordsInside: layout.arrangement == PauseArrangement.across,
        padding: wide ? EdgeInsets.only(right: layout.side) : EdgeInsets.symmetric(horizontal: layout.side),
      ),
    );
  }

  Widget _buildExtras({required bool closes, bool words = true}) => Material(
    type: MaterialType.transparency,
    child: PauseExtras(
      controller: _screen,
      client: widget.client,
      arrival: _arrival,
      onLeave: _giveBackFocus,
      closes: closes,
      words: words,
    ),
  );

  Widget _buildTime(PauseLayout layout) {
    return PauseTime(
      controller: _screen,
      player: widget.player,
      arrival: _arrival,
      following: widget.following,
      isEpisode: widget.item.kind == MediaKind.episode,
      onLeave: _giveBackFocus,
      shape: layout.timeShape,
    );
  }

  /// Something that stands over the player's buttons instead of among them.
  Widget _overVideo({required bool shown, required Widget child}) => IgnorePointer(
    ignoring: !shown,
    child: AnimatedOpacity(
      opacity: shown ? 1 : 0,
      duration: const Duration(milliseconds: 200),
      child: _holding(Material(type: MaterialType.transparency, child: child)),
    ),
  );

  /// Keeps the buttons while a finger is on it.
  Widget _holding(Widget child, {HitTestBehavior behavior = HitTestBehavior.deferToChild}) => Listener(
    behavior: behavior,
    onPointerDown: (event) => widget.chrome.recordPointerDown(event.pointer),
    onPointerUp: (event) => widget.chrome.recordPointerUp(event.pointer),
    onPointerCancel: (event) => widget.chrome.recordPointerUp(event.pointer),
    child: child,
  );

  Widget _buildCast({required bool shown}) {
    final usable = shown && _screen.castShown;
    return IgnorePointer(
      ignoring: !usable,
      child: ExcludeFocus(
        excluding: !usable,
        child: AnimatedBuilder(
          animation: _castMotion,
          builder: (context, child) => _castMotion.value == 0 ? const SizedBox.shrink() : child!,
          child: AnimatedOpacity(
            opacity: shown ? 1 : 0,
            duration: const Duration(milliseconds: 200),
            child: FadeTransition(
              opacity: _castMotion,
              // It leaves with everything else when the film plays.
              child: PauseLeaving(
                stay: _stay,
                towards: const Offset(14, 0),
                // A click between two lines is not one on the film behind them.
                child: _holding(
                  behavior: HitTestBehavior.opaque,
                  Material(
                    type: MaterialType.transparency,
                    child: _PausePart(
                      child: PauseCastPanel(
                        controller: _screen,
                        item: widget.item,
                        client: widget.client,
                        arrival: _castMotion,
                        touch: widget.touch,
                        onLeave: _giveBackFocus,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Tells the pause screen's own things from the player's buttons.
class _PausePart extends StatelessWidget {
  const _PausePart({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// The frame that closes in on the picture, and the shade that what stands on
/// it needs to be read.
class _Surroundings extends StatelessWidget {
  const _Surroundings({required this.layout, required this.arrival, required this.stay, required this.castArrival});

  final PauseLayout layout;
  final Animation<double> arrival;
  final Animation<double> stay;
  final Animation<double> castArrival;

  static const LinearGradient _shade = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0x59000308), Color(0x1F000308), Color(0x1F000308)],
    stops: [0, 0.3, 1],
  );

  /// A phone's controls darken the picture already.
  static const LinearGradient _phoneShade = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0x59000308), Color(0x14000308), Color(0x14000308), Color(0x80000308)],
    stops: [0, 0.3, 0.55, 1],
  );

  /// The picture ends in the dark that the scenes and the title stand on.
  static const LinearGradient _dissolve = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0x00000308), Color(0x26000308), Color(0x78000308), Color(0xC9000308), Color(0xF0000308)],
    stops: [0, 0.25, 0.5, 0.75, 1],
  );

  @override
  Widget build(BuildContext context) {
    final wide = layout.arrangement == PauseArrangement.wide;
    return AnimatedBuilder(
      animation: Listenable.merge([arrival, stay]),
      builder: (context, _) => LayoutBuilder(
        builder: (context, constraints) {
          final come = pauseArrivalCurve.transform((arrival.value / 0.8).clamp(0.0, 1.0));
          final progress = come * PauseLeaving.left(stay.value);
          final fade = AlwaysStoppedAnimation(1 - progress);
          final height = constraints.maxHeight;
          final frame = Rect.lerp(layout.picture, layout.frame, progress)!;
          final end = math.min(frame.bottom, height);
          final start = math.min(layout.scenesTop(height) - height * 0.07, end - 1);
          return Stack(
            children: [
              // An upright phone has it all on black.
              if (layout.arrangement != PauseArrangement.below)
                Positioned.fill(
                  child: RasterizedGradient(gradient: wide ? _shade : _phoneShade, fade: fade),
                ),
              if (wide)
                Positioned(
                  left: 0,
                  right: 0,
                  top: start,
                  height: end - start,
                  child: RasterizedGradient(gradient: _dissolve, fade: fade),
                ),
              Positioned.fill(
                child: CustomPaint(
                  painter: _FramePainter(
                    opening: RRect.fromRectAndRadius(frame, Radius.circular(layout.corner * progress)),
                    progress: progress,
                    dissolves: wide,
                    time: wide ? layout.time : null,
                  ),
                ),
              ),
              Positioned.fill(
                child: FadeTransition(
                  opacity: AnimationMin(castArrival, stay),
                  child: _CastShade(panel: layout.cast, below: layout.arrangement == PauseArrangement.below),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _FramePainter extends CustomPainter {
  const _FramePainter({required this.opening, required this.progress, required this.dissolves, required this.time});

  /// What is still to be seen of the picture.
  final RRect opening;
  final double progress;

  /// Its lower edge is not to be seen.
  final bool dissolves;

  /// Where the time stands, on a shade of its own.
  final Rect? time;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0) return;
    final window = Offset.zero & size;
    if (time case final time?) _paintShade(canvas, window, time);
    final rim = Colors.white.withValues(alpha: 0.2 * progress);
    canvas
      ..drawPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(window)
          ..addRRect(opening),
        Paint()..color = Colors.black,
      )
      ..drawRRect(
        opening,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: dissolves
                ? [rim, rim.withValues(alpha: rim.a * 0.4), rim.withValues(alpha: 0)]
                : [rim, rim.withValues(alpha: rim.a * 0.5)],
            stops: dissolves ? const [0, 0.45, 0.8] : null,
          ).createShader(opening.outerRect),
      );
  }

  /// Darkens the picture around [time], however bright it is there.
  void _paintShade(Canvas canvas, Rect window, Rect time) {
    final across = time.width * 1.8;
    final down = time.height * 2.1;
    canvas
      ..save()
      ..clipRect(window)
      ..translate(time.right, time.top + time.height * 0.38)
      ..scale(1, down / across)
      ..drawCircle(
        Offset.zero,
        across,
        Paint()
          ..shader = RadialGradient(
            colors: [
              for (final strength in const [0.78, 0.71, 0.53, 0.28, 0.08, 0.0])
                Color.fromRGBO(0, 3, 8, strength * progress),
            ],
            stops: const [0, 0.25, 0.45, 0.65, 0.84, 1],
          ).createShader(Rect.fromCircle(center: Offset.zero, radius: across)),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_FramePainter oldDelegate) =>
      oldDelegate.opening != opening ||
      oldDelegate.progress != progress ||
      oldDelegate.dissolves != dissolves ||
      oldDelegate.time != time;
}

/// Darkens the side of the picture that the cast stands on.
class _CastShade extends StatelessWidget {
  const _CastShade({required this.panel, required this.below});

  final Rect panel;
  final bool below;

  @override
  Widget build(BuildContext context) {
    // There the cast stands on black already.
    if (below) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        final reach = math.max(0.0, constraints.maxWidth - panel.left);
        return Align(
          alignment: Alignment.centerRight,
          child: SizedBox(
            width: math.min(reach * 1.6, constraints.maxWidth),
            height: double.infinity,
            child: const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0x00000308), Color(0xC2000308), Color(0xE6000308)],
                  stops: [0, 0.42, 1],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// A chosen scene grows from its small picture to the size of the film, and
/// gives way to the film once that is there.
class _Dive extends StatefulWidget {
  const _Dive({super.key, required this.chosen, required this.film, required this.player, required this.onDone});

  final ChosenScene chosen;

  /// Where the film's picture is.
  final Rect film;
  final Player player;
  final VoidCallback onDone;

  @override
  State<_Dive> createState() => _DiveState();
}

class _DiveState extends State<_Dive> with TickerProviderStateMixin {
  late final AnimationController _growth = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 340),
  );
  late final AnimationController _leaving = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
  );
  late final CurvedAnimation _size = CurvedAnimation(parent: _growth, curve: Curves.easeInOutCubic);
  StreamSubscription<void>? _restart;
  Timer? _patience;
  bool _landed = false;

  @override
  void initState() {
    super.initState();
    _restart = widget.player.streams.playbackRestart.listen((_) => _land());
    // The film can be slow to come; the player shows that itself.
    _patience = Timer(const Duration(seconds: 8), _land);
    unawaited(_growth.forward().then((_) => _leave()));
  }

  @override
  void dispose() {
    unawaited(_restart?.cancel());
    _patience?.cancel();
    _size.dispose();
    _growth.dispose();
    _leaving.dispose();
    super.dispose();
  }

  void _land() {
    _landed = true;
    _leave();
  }

  void _leave() {
    if (!mounted || !_landed || !_growth.isCompleted || _leaving.isAnimating) return;
    unawaited(_leaving.forward().then((_) => widget.onDone()));
  }

  @override
  Widget build(BuildContext context) {
    final chosen = widget.chosen;
    return AnimatedBuilder(
      animation: Listenable.merge([_size, _leaving]),
      builder: (context, picture) {
        final place = Rect.lerp(chosen.place, widget.film, _size.value)!;
        return Stack(
          children: [
            Positioned.fromRect(
              rect: place,
              child: Opacity(
                opacity: 1 - Curves.easeOut.transform(_leaving.value),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10 * (1 - _size.value)),
                  child: PauseScenePicture(
                    scene: chosen.scene,
                    frame: chosen.frame,
                    size: place.size,
                    quality: FilterQuality.high,
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
