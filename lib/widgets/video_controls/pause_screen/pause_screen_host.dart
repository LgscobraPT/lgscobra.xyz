import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../media/media_item.dart';
import '../../../media/media_kind.dart';
import '../../../media/media_server_client.dart';
import '../../../mpv/mpv.dart';
import '../../rasterized_gradient.dart';
import '../player_chrome_controller.dart';
import '../scene_flight/makes_way_for_flight.dart';
import '../widgets/scrub_preview.dart';
import 'pause_arriving.dart';
import 'pause_cast_panel.dart';
import 'pause_extras.dart';
import 'pause_layout.dart';
import 'pause_picture.dart';
import 'pause_screen_controller.dart';
import 'pause_screen_scope.dart';
import 'pause_time.dart';

/// The player with its pause screen: the time, and who is in the film.
///
/// The film's own picture stays where it is, whole and in full size. It could
/// only be moved as often as the film shows a new picture, 24 times a second,
/// and that looks rough. It darkens a little instead, the same for every shape
/// of film, and everything else is drawn over it at the speed of the screen.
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
    required this.following,
    required this.fills,
    required this.touch,
    required this.child,
  });

  final PauseScreenController controller;
  final PlayerChromeController chrome;
  final Player player;
  final MediaItem item;
  final MediaServerClient? client;

  /// How long each of the next episodes is.
  final List<Duration> following;

  /// The picture is cropped, stretched or zoomed to cover the window.
  final bool fills;

  /// A phone's or tablet's controls.
  final bool touch;

  final Widget child;

  @override
  State<PauseScreenHost> createState() => _PauseScreenHostState();
}

class _PauseScreenHostState extends State<PauseScreenHost> with TickerProviderStateMixin {
  static const Duration _in = Duration(milliseconds: 720);
  static const Duration _out = Duration(milliseconds: 220);

  /// What both small buttons take with their words, in any language.
  static const double _wordsWidth = 300;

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

  /// Where things go while it is up or on its way. Null while the player is
  /// as it always was.
  PauseLayout? _layout;
  Size _size = Size.zero;
  double? _aspect;
  bool _asking = false;

  PauseScreenController get _screen => widget.controller;

  @override
  void initState() {
    super.initState();
    _screen.addListener(_onScreenChanged);
    widget.chrome.addListener(_onChromeChanged);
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
    _early.dispose();
    _arrival.dispose();
    _stay.dispose();
    _makingRoom.dispose();
    _castMotion.dispose();
    super.dispose();
  }

  void _onScreenChanged() {
    if (!mounted) return;
    if (_screen.isComing) {
      if (_layout == null) {
        unawaited(_prepare());
      } else {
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

  /// Puts everything in its place, unseen, while the pause is still young.
  Future<void> _prepare() async {
    if (_asking) return;
    // Only a phone has to know where the picture ends.
    if (widget.touch) {
      _asking = true;
      try {
        _aspect = await _picture.aspect() ?? _aspect;
      } finally {
        _asking = false;
      }
      if (!mounted || !_screen.isComing) return;
    }
    final layout = _resolve();
    if (layout == null) return;
    setState(() => _layout = layout);
    _reserve();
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

  /// Tells how far up the time reaches, for subtitles and the skip button.
  void _reserve() {
    final layout = _layout;
    if (layout == null) return;
    // On a phone on its side the time is at the top.
    _screen.covered.value = layout.arrangement == PauseArrangement.across ? 0 : _size.height - layout.time.top;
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
            Positioned.fill(
              key: const ValueKey('player'),
              child: PauseScreenScope(
                endTimeGone: wide ? _endTimeGone : null,
                titleRoom: wide ? layout!.titleRoom : null,
                time: wide ? _aside(_buildTimeAtEnd(layout!)) : null,
                extras: wide
                    ? _aside(_buildExtras(closes: true, words: layout!.titleRoom - layout.side >= _wordsWidth))
                    : null,
                child: widget.child,
              ),
            ),
            if (layout != null) ...[
              if (!wide) ..._buildForPhone(layout, shown: shown),
              Positioned.fromRect(
                key: const ValueKey('cast'),
                rect: layout.cast,
                child: MakesWayForPreview(
                  preview: widget.chrome.preview,
                  child: _buildCast(shown: shown),
                ),
              ),
            ],
          ],
        );
      },
    );
  }

  List<Widget> _buildForPhone(PauseLayout layout, {required bool shown}) {
    final below = layout.arrangement == PauseArrangement.below;
    final extras = layout.extras;
    return [
      if (extras != null) ...[
        Positioned(
          key: const ValueKey('time'),
          left: layout.time.left,
          bottom: _size.height - layout.time.bottom,
          child: _overVideo(
            shown: shown,
            child: MakesWayForPreview(preview: widget.chrome.preview, child: _aside(_buildTimeAtEnd(layout))),
          ),
        ),
        Positioned(
          key: const ValueKey('extras'),
          left: extras.dx,
          top: extras.dy,
          child: _overVideo(
            shown: shown,
            child: _aside(_buildExtras(closes: false), towards: const Offset(0, -14)),
          ),
        ),
      ] else
        Positioned.fromRect(
          key: const ValueKey('time'),
          rect: layout.time,
          child: _overVideo(
            shown: shown,
            child: below
                ? MakesWayForPreview(preview: widget.chrome.preview, child: _buildLine(layout))
                : _buildLine(layout),
          ),
        ),
    ];
  }

  /// The time with the button for the cast at its side.
  Widget _buildLine(PauseLayout layout) {
    final below = layout.arrangement == PauseArrangement.below;
    return _aside(
      Row(
        crossAxisAlignment: below ? CrossAxisAlignment.end : CrossAxisAlignment.center,
        children: [
          Expanded(child: _buildTime(layout)),
          SizedBox(width: below ? 12 : 24),
          _buildExtras(closes: false, words: layout.time.width > 800),
        ],
      ),
      towards: Offset(0, below ? 14 : -14),
    );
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

  /// The time as wide as it is to be, with the margin at its side.
  Widget _buildTimeAtEnd(PauseLayout layout) => Padding(
    padding: EdgeInsets.only(right: layout.side - PauseTime.beyond),
    child: SizedBox(width: layout.time.width + PauseTime.beyond, child: _buildTime(layout)),
  );

  Widget _buildTime(PauseLayout layout) => Material(
    type: MaterialType.transparency,
    child: PauseTime(
      controller: _screen,
      player: widget.player,
      arrival: _arrival,
      following: widget.following,
      isEpisode: widget.item.kind == MediaKind.episode,
      onLeave: _giveBackFocus,
      shape: layout.timeShape,
    ),
  );

  /// Something that stands over the player's buttons instead of among them.
  Widget _overVideo({required bool shown, required Widget child}) => IgnorePointer(
    ignoring: !shown,
    child: AnimatedOpacity(
      opacity: shown ? 1 : 0,
      duration: const Duration(milliseconds: 200),
      child: MakesWayForFlight(
        flight: widget.chrome.flight,
        child: _holding(Material(type: MaterialType.transparency, child: child)),
      ),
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

/// The dark that what stands on the picture needs to be read. It belongs to the
/// window and not to the picture, so that every shape of film looks the same.
class _Surroundings extends StatelessWidget {
  const _Surroundings({required this.layout, required this.arrival, required this.stay, required this.castArrival});

  final PauseLayout layout;
  final Animation<double> arrival;
  final Animation<double> stay;
  final Animation<double> castArrival;

  static const LinearGradient _shade = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0x1F000308), Color(0x1F000308)],
  );

  /// A phone's controls darken the picture already.
  static const LinearGradient _phoneShade = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0x59000308), Color(0x14000308), Color(0x14000308), Color(0x80000308)],
    stops: [0, 0.3, 0.55, 1],
  );

  /// What the title and the time stand on.
  static const LinearGradient _ground = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0x00000308), Color(0x0F000308), Color(0x2E000308), Color(0x57000308), Color(0x80000308)],
    stops: [0, 0.2, 0.45, 0.7, 1],
  );

  @override
  Widget build(BuildContext context) {
    final wide = layout.arrangement == PauseArrangement.wide;
    return AnimatedBuilder(
      animation: Listenable.merge([arrival, stay]),
      builder: (context, _) => LayoutBuilder(
        builder: (context, constraints) {
          final come = pauseArrivalCurve.transform((arrival.value / 0.8).clamp(0.0, 1.0));
          final fade = AlwaysStoppedAnimation(1 - come * PauseLeaving.left(stay.value));
          final height = constraints.maxHeight;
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
                  top: math.max(0, layout.time.top - height * 0.1),
                  bottom: 0,
                  child: RasterizedGradient(gradient: _ground, fade: fade),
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
