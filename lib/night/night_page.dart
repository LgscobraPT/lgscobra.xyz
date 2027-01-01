import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../focus/dpad_navigator.dart';
import '../focus/input_mode_tracker.dart';
import '../focus/key_event_utils.dart';
import '../i18n/strings.g.dart';
import '../media/ids.dart';
import '../media/media_server_client.dart';
import '../services/download_artwork_service.dart';
import '../services/download_storage_service.dart';
import '../theme/mono_theme.dart';
import '../utils/formatters.dart';
import '../utils/platform_detector.dart';
import '../watch_together/widgets/stage_actions.dart';
import '../widgets/app_bar_back_button.dart';
import '../widgets/app_icon.dart';
import '../widgets/optimized_media_image.dart';
import '../widgets/window_frame.dart';
import 'night_pictures.dart';
import 'night_watch.dart';
import 'signs_of_life.dart';

part 'night_scenes.dart';

const Color _black = Color(0xFF030406);
const Color _moonlight = Color(0xFFFFE9B8);

/// What somebody says the next time they touch anything.
@immutable
class NightAnswer {
  /// [mark] is the last thing they remember.
  const NightAnswer.from(NightMark this.mark);

  /// They were there all along.
  const NightAnswer.awake() : mark = null;

  final NightMark? mark;
}

/// A dark room until somebody touches anything, and then the scenes of the
/// night, to find the last one they remember.
///
/// Pops a [NightAnswer], or nothing if they only leave.
class NightPage extends StatefulWidget {
  const NightPage({super.key, required this.night, required this.pictures, this.client});

  final Night night;
  final NightPictures pictures;
  final MediaServerClient? client;

  static PageRoute<NightAnswer> route({
    required Night night,
    required NightPictures pictures,
    MediaServerClient? client,
  }) => PageRouteBuilder<NightAnswer>(
    // The player stays as it is underneath: a picture to go back to.
    opaque: false,
    transitionDuration: const Duration(milliseconds: 1600),
    reverseTransitionDuration: const Duration(milliseconds: 320),
    pageBuilder: (_, _, _) => NightPage(night: night, pictures: pictures, client: client),
    transitionsBuilder: (_, animation, _, child) => FadeTransition(opacity: animation, child: child),
  );

  @override
  State<NightPage> createState() => _NightPageState();
}

class _NightPageState extends State<NightPage> with TickerProviderStateMixin, WidgetsBindingObserver {
  late final List<int> _scenes = widget.night.scenes;
  late int _chosen = _scenes.indexOf(widget.night.guess);

  /// Where among [_scenes] the strip is, which runs after [_chosen].
  late final AnimationController _place = AnimationController.unbounded(vsync: this, value: _chosen.toDouble());

  /// The room lights up.
  late final AnimationController _light = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
    reverseDuration: Duration.zero,
  );

  late final SignsOfLife _signs = SignsOfLife(_wake);
  final FocusNode _room = FocusNode(debugLabel: 'NightRoom');
  final FocusNode _strip = FocusNode(debugLabel: 'NightScenes');
  final GlobalKey _moonKey = GlobalKey();
  final GlobalKey _pageKey = GlobalKey();

  bool _asleep = true;

  /// The key that woke the page does nothing else, not even when let go.
  LogicalKeyboardKey? _wakingKey;

  /// Where the moon goes when the room lights up.
  Offset? _landing;

  /// The same few pixels all night would stay on some screens for good.
  Timer? _drifting;
  int _minutes = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _signs;
    _room.addListener(_keepFocus);
    _drifting = Timer.periodic(const Duration(minutes: 1), (_) => setState(() => _minutes++));
    WidgetsBinding.instance.addPostFrameCallback((_) => WindowFrame.controlsVisible.value = !_asleep);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    WindowFrame.controlsVisible.value = true;
    _drifting?.cancel();
    _signs.dispose();
    _place.dispose();
    _light.dispose();
    _room
      ..removeListener(_keepFocus)
      ..dispose();
    _strip.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // A phone that is unlocked in the morning.
    if (state == AppLifecycleState.resumed) _wake();
  }

  /// The player and the page under it still reach for the keys, and a key that
  /// gets to them would play in the dark.
  void _keepFocus() {
    if (_room.hasFocus) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _room.hasFocus || ModalRoute.of(context)?.isCurrent != true) return;
      // Goes to whatever had it last in here.
      FocusScope.of(context).requestFocus();
    });
  }

  /// Waits for whatever woke it to have gone by, so that it is not taken for an
  /// answer.
  void _wake() {
    if (!_asleep) return;
    scheduleMicrotask(() {
      if (!mounted || !_asleep) return;
      _drifting?.cancel();
      final moon = _moonKey.currentContext?.findRenderObject();
      final page = _pageKey.currentContext?.findRenderObject();
      setState(() {
        _asleep = false;
        if (moon is RenderBox && page is RenderBox && moon.hasSize) {
          _landing = moon.localToGlobal(moon.size.center(Offset.zero), ancestor: page);
        }
      });
      WindowFrame.controlsVisible.value = true;
      if (MediaQuery.disableAnimationsOf(context)) {
        _light.value = 1;
      } else {
        unawaited(_light.forward());
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _strip.requestFocus();
      });
    });
  }

  NightMark get _mark => widget.night.marks[_scenes[_chosen]];

  void _choose(int scene, {bool glide = true}) {
    final next = scene.clamp(0, _scenes.length - 1);
    if (next != _chosen) setState(() => _chosen = next);
    if (!glide || MediaQuery.disableAnimationsOf(context)) {
      _place.value = next.toDouble();
      return;
    }
    unawaited(
      _place.animateTo(next.toDouble(), duration: const Duration(milliseconds: 420), curve: Curves.easeOutCubic),
    );
  }

  /// The strip under a finger, in scenes.
  void _drag(double scenes) {
    _place.value = (_place.value + scenes).clamp(-0.3, _scenes.length - 0.7);
    final nearest = _place.value.round().clamp(0, _scenes.length - 1);
    if (nearest != _chosen) setState(() => _chosen = nearest);
  }

  void _letGo(double scenesPerSecond) => _choose((_place.value + scenesPerSecond * 0.16).round());

  void _watch() => Navigator.pop(context, NightAnswer.from(_mark));

  void _stayedUp() => Navigator.pop(context, const NightAnswer.awake());

  KeyEventResult _onRoomKey(FocusNode node, KeyEvent event) {
    if (_asleep) {
      _wakingKey = event.logicalKey;
      _wake();
      return KeyEventResult.handled;
    }
    return _isStillWaking(event) ? KeyEventResult.handled : handleBackKeyNavigation(context, event);
  }

  bool _isStillWaking(KeyEvent event) {
    if (event.logicalKey != _wakingKey) return false;
    if (event is! KeyRepeatEvent) _wakingKey = null;
    return event is! KeyDownEvent;
  }

  KeyEventResult _onStripKey(FocusNode node, KeyEvent event) {
    if (_isStillWaking(event)) return KeyEventResult.handled;
    final key = event.logicalKey;
    if (key.isSelectKey || key == LogicalKeyboardKey.space) return handleOneShotSelect(event, _watch);
    final step = switch (key) {
      LogicalKeyboardKey.arrowLeft => -1,
      LogicalKeyboardKey.arrowRight => 1,
      _ => 0,
    };
    if (step != 0) {
      if (event is! KeyUpEvent) _choose(_chosen + step);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      if (event is KeyDownEvent) node.focusInDirection(TraversalDirection.down);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Theme(
      data: theme.brightness == Brightness.dark ? theme : monoTheme(MonoPalette.cobra),
      child: PopScope(
        canPop: !_asleep,
        onPopInvokedWithResult: (didPop, _) => didPop ? null : _wake(),
        child: Focus(
          focusNode: _room,
          autofocus: true,
          onKeyEvent: _onRoomKey,
          child: Material(
            key: _pageKey,
            color: _black,
            child: MouseRegion(
              cursor: _asleep ? SystemMouseCursors.none : MouseCursor.defer,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  IgnorePointer(
                    ignoring: _asleep,
                    child: ExcludeFocus(
                      excluding: _asleep,
                      child: ExcludeSemantics(excluding: _asleep, child: _buildLit()),
                    ),
                  ),
                  IgnorePointer(child: _buildMoon()),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The moon and the hour it stopped, all there is in the dark. As the room
  /// lights up the moon flies to its place among the episodes.
  Widget _buildMoon() => LayoutBuilder(
    builder: (context, constraints) {
      final center = constraints.biggest.center(Offset.zero);
      final drift = Offset(
        math.sin(_minutes * 0.9) * constraints.maxWidth * 0.06,
        math.cos(_minutes * 0.7) * constraints.maxHeight * 0.06 - constraints.maxHeight * 0.06,
      );
      final paused = t.night.pausedAt(time: _clock(context, widget.night.stoppedAt));
      return AnimatedBuilder(
        animation: _light,
        builder: (context, _) {
          if (_light.isCompleted) return const SizedBox.shrink();
          final way = Curves.easeInOutCubic.transform(_light.value);
          final at = Offset.lerp(center + drift, _landing ?? center, way)!;
          final words = (1 - _light.value * 4).clamp(0.0, 1.0);
          return Stack(
            children: [
              Positioned(
                left: at.dx - 20,
                top: at.dy - 20,
                width: 40,
                height: 40,
                child: _Moon(size: lerpDouble(30, _NightLine.moon, way)!, strength: lerpDouble(0.34, 1, way)!),
              ),
              if (words > 0)
                Positioned(
                  left: 0,
                  right: 0,
                  top: center.dy + drift.dy + 30,
                  child: Transform.translate(
                    offset: Offset(drift.dx, 0),
                    child: Text(
                      paused,
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 14, color: Colors.white.withValues(alpha: 0.3 * words)),
                    ),
                  ),
                ),
            ],
          );
        },
      );
    },
  );

  Widget _buildLit() => Stack(
    fit: StackFit.expand,
    children: [
      _Arriving(
        light: _light,
        from: 0.1,
        rise: 0,
        child: _NightSky(pictures: widget.pictures, scene: _chosen),
      ),
      SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => constraints.maxHeight < 480 && constraints.maxWidth > constraints.maxHeight
              ? _buildFlat(context, constraints.biggest)
              : _buildUpright(context, constraints.biggest),
        ),
      ),
      if (!PlatformDetector.isTV())
        SafeArea(
          child: Align(
            alignment: Alignment.topLeft,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: _Arriving(
                light: _light,
                from: 0.6,
                rise: 0,
                child: const AppBarBackButton(style: BackButtonStyle.plain),
              ),
            ),
          ),
        ),
    ],
  );

  static String _clock(BuildContext context, DateTime time) =>
      formatClockTime(time, is24Hour: MediaQuery.alwaysUse24HourFormatOf(context));

  Widget _buildWords(BuildContext context, {required TextAlign align, required double title}) {
    final time = _clock(context, widget.night.lastSign);
    return _Arriving(
      light: _light,
      from: 0.15,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: align == TextAlign.center ? CrossAxisAlignment.center : CrossAxisAlignment.start,
        children: [
          Text(
            t.night.title,
            textAlign: align,
            style: TextStyle(
              fontSize: title,
              height: 1.15,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.6,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 10),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Text(
              widget.night.titles.length > 1 ? t.night.hint(time: time) : t.night.hintOne(time: time),
              textAlign: align,
              style: TextStyle(fontSize: 15, height: 1.45, color: Colors.white.withValues(alpha: 0.64)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildScenes({required double width, required double picture, required double ratio}) => _Arriving(
    light: _light,
    from: 0.1,
    rise: 0,
    child: _NightScenes(
      key: const ValueKey('night scenes'),
      night: widget.night,
      scenes: _scenes,
      pictures: widget.pictures,
      client: widget.client,
      place: _place,
      light: _light,
      focusNode: _strip,
      width: width,
      picture: Size(picture, picture / ratio),
      describe: (scene) => _caption(context, scene).join(', '),
      onKeyEvent: _onStripKey,
      onDrag: _drag,
      onLetGo: _letGo,
      onChoose: _choose,
      chosen: _chosen,
    ),
  );

  List<String> _caption(BuildContext context, int scene) {
    final mark = widget.night.marks[_scenes[scene]];
    final item = widget.night.titles[mark.title].item;
    return [
      toBulletedString([
        ?formatSeasonEpisodeLabel(item.parentIndex, item.index),
        if (item.title case final title? when title.isNotEmpty) title,
      ]),
      toBulletedString([formatDurationTimestamp(mark.position), t.night.around(time: _clock(context, mark.at))]),
    ];
  }

  Widget _buildCaption(BuildContext context) {
    final lines = _caption(context, _chosen);
    return _Arriving(
      light: _light,
      from: 0.35,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            lines[0],
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 17, height: 1.3, fontWeight: FontWeight.w600, color: Colors.white),
          ),
          const SizedBox(height: 3),
          Text(
            lines[1],
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              height: 1.35,
              color: Colors.white.withValues(alpha: 0.64),
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLine() => _NightLine(
    night: widget.night,
    scenes: _scenes,
    place: _place,
    light: _light,
    moonKey: _moonKey,
    chosen: _chosen,
    onChoose: (scene) => _choose(scene),
  );

  Widget _buildButtons({required bool stacked}) {
    final watch = StageButton(
      main: true,
      expand: stacked,
      height: stacked ? 50 : 48,
      icon: Symbols.play_arrow_rounded,
      label: t.night.fromHere,
      onPressed: _watch,
    );
    final awake = StageButton(expand: stacked, height: stacked ? 46 : 48, label: t.night.awake, onPressed: _stayedUp);
    return _Arriving(
      light: _light,
      from: 0.5,
      child: stacked
          ? Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [watch, const SizedBox(height: 10), awake],
            )
          : Wrap(alignment: WrapAlignment.center, spacing: 10, runSpacing: 10, children: [watch, awake]),
    );
  }

  double _ratio() => (widget.pictures.aspectRatio ?? 16 / 9).clamp(1.2, 2.6);

  /// A computer, a television, and a phone held upright.
  Widget _buildUpright(BuildContext context, Size size) {
    final narrow = size.width < 600;
    final side = narrow ? 24.0 : 40.0;
    return ListenableBuilder(
      listenable: widget.pictures,
      builder: (context, _) {
        final ratio = _ratio();
        // What the words, the line and the buttons need below and above it.
        final height = math.max(140.0, size.height - (narrow ? 470 : 400));
        final picture = math.min(height * ratio, narrow ? size.width * 0.76 : (size.width * 0.42).clamp(340.0, 620.0));
        final page = Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Padding(
              padding: EdgeInsets.symmetric(horizontal: side),
              child: _buildWords(context, align: TextAlign.center, title: narrow ? 28 : 34),
            ),
            SizedBox(height: narrow ? 30 : 36),
            _buildScenes(width: size.width, picture: picture, ratio: ratio),
            const SizedBox(height: 20),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: side),
              child: _buildCaption(context),
            ),
            const SizedBox(height: 22),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: side),
              child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 560), child: _buildLine()),
            ),
            SizedBox(height: narrow ? 30 : 28),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: side),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: _buildButtons(stacked: narrow),
              ),
            ),
          ],
        );
        // Large letters on a small phone.
        return SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: size.height),
            child: page,
          ),
        );
      },
    );
  }

  /// A phone on its side: the words and the buttons next to the scenes.
  Widget _buildFlat(BuildContext context, Size size) {
    final words = (size.width * 0.36).clamp(220.0, 340.0);
    final scenes = size.width - words - 24 - 32;
    return ListenableBuilder(
      listenable: widget.pictures,
      builder: (context, _) {
        final ratio = _ratio();
        final picture = math.min(math.max(90.0, size.height - 170) * ratio, scenes * 0.66);
        return Row(
          children: [
            const SizedBox(width: 24),
            SizedBox(
              width: words,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 44),
                    _buildWords(context, align: TextAlign.start, title: 24),
                    const SizedBox(height: 18),
                    _buildButtons(stacked: true),
                    const SizedBox(height: 12),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 32),
            SizedBox(
              width: scenes,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  // They come out from behind the words.
                  ShaderMask(
                    blendMode: BlendMode.dstIn,
                    shaderCallback: (bounds) => LinearGradient(
                      colors: const [Colors.transparent, Colors.white],
                      stops: [0, math.min(1, 56 / bounds.width)],
                    ).createShader(bounds),
                    child: ClipRect(
                      clipper: const _Sides(),
                      child: _buildScenes(width: scenes, picture: picture, ratio: ratio),
                    ),
                  ),
                  const SizedBox(height: 12),
                  _buildCaption(context),
                  const SizedBox(height: 14),
                  Padding(padding: const EdgeInsets.only(right: 24), child: _buildLine()),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Cuts off what is beside it, and leaves the shadows under it alone.
class _Sides extends CustomClipper<Rect> {
  const _Sides();

  @override
  Rect getClip(Size size) => Rect.fromLTRB(0, -size.height, size.width, size.height * 2);

  @override
  bool shouldReclip(_Sides oldClipper) => false;
}

/// Comes up once the light has reached [from].
class _Arriving extends StatelessWidget {
  const _Arriving({required this.light, required this.from, this.rise = 14, required this.child});

  final Animation<double> light;
  final double from;
  final double rise;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: light,
    builder: (context, child) {
      final here = Curves.easeOutCubic.transform(((light.value - from) / 0.5).clamp(0.0, 1.0));
      return Opacity(
        opacity: here,
        child: Transform.translate(offset: Offset(0, rise * (1 - here)), child: child),
      );
    },
    child: child,
  );
}
