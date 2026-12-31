import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../services/agent_control_service.dart';
import '../services/device_performance.dart';
import '../services/settings_service.dart';
import '../utils/app_logger.dart';
import 'opening_art.dart';
import 'opening_mode.dart';
import 'opening_painter.dart';
import 'opening_sound.dart';
import 'opening_timeline.dart';

/// Plays the opening over the app while the app starts below it, and then opens
/// onto the first page.
///
/// It costs no time of its own if it can help it: signing in goes on
/// underneath. When the app needs longer than the opening lasts, the screen
/// that says what it is waiting for takes over. A click, a tap or a key skips
/// it.
class AppOpening extends StatefulWidget {
  const AppOpening({super.key, required this.child, this.sound = const OpeningSound(), this.loadArt = _loadArt});

  final Widget child;
  final OpeningSound sound;
  final Future<OpeningArt> Function() loadArt;

  static Future<OpeningArt> _loadArt() => OpeningArt.load(rootBundle);

  static _AppOpeningState? _current;

  /// Completes when nothing moves that a long frame could disturb, or at once
  /// if no opening is playing. Whoever is about to build a large page waits for
  /// it.
  static Future<void> calm() async {
    final current = _current;
    if (current == null || !current._playing) return;
    await current._calm.future.timeout(const Duration(seconds: 4), onTimeout: () {});
  }

  /// The first page says that it has something to load, and [pageShown] when it
  /// can be looked at.
  static void pageLoading() => _current?._pageLoading = true;

  static void pageShown() => _current?._onPageShown();

  /// Ends it at once, for whatever cannot wait to be seen.
  static void dismiss() {
    _current?.widget.sound.stop();
    _current?._finish();
  }

  /// Plays it again over the page that is open, with or without its sound.
  static void replay({required bool withSound}) => unawaited(_current?._replay(withSound: withSound));

  @override
  State<AppOpening> createState() => _AppOpeningState();
}

class _AppOpeningState extends State<AppOpening> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  /// How long the first page may take to load its pictures before one sees it
  /// without them.
  static const double _picturePatience = 0.7;
  static const double _loadPatience = 2.6;
  static const Duration _firstFramePatience = Duration(milliseconds: 500);

  late final Ticker _ticker = createTicker(_onTick);
  final ValueNotifier<double> _time = ValueNotifier(0);
  final ValueNotifier<double> _reveal = ValueNotifier(0);
  final ValueNotifier<double> _shade = ValueNotifier(1);

  /// Below 1 while the finished logo gives way to what is under it.
  final ValueNotifier<double> _opacity = ValueNotifier(1);
  Completer<void> _calm = Completer();
  OpeningArt? _art;

  /// Black covers the app from the first frame, before it is known whether
  /// there will be an opening at all.
  bool _covering = !agentControlEnabled;
  bool _playing = !agentControlEnabled;
  bool _isReplay = false;
  bool _skipped = false;
  bool _pageLoading = false;
  double? _pushedAt;
  double? _shownAt;
  double? _revealFrom;
  double? _fadeFrom;
  double _now = 0;
  Timer? _heldFrame;

  /// How far the clock was moved forward by skipping.
  double _skippedTime = 0;

  @override
  void initState() {
    super.initState();
    AppOpening._current = this;
    // Before the app adds itself: the back button is asked here first.
    WidgetsBinding.instance.addObserver(this);
    FocusManager.instance.addEarlyKeyEventHandler(_onKey);
    if (_playing) {
      // What the system shows while an app starts stays until there is more to
      // see than black, though never for long.
      WidgetsBinding.instance.deferFirstFrame();
      _heldFrame = Timer(const Duration(seconds: 1), _showFirstFrame);
      unawaited(_begin());
    }
  }

  void _showFirstFrame() {
    if (_heldFrame == null) return;
    _heldFrame!.cancel();
    _heldFrame = null;
    WidgetsBinding.instance.allowFirstFrame();
  }

  @override
  void dispose() {
    if (AppOpening._current == this) AppOpening._current = null;
    _showFirstFrame();
    FocusManager.instance.removeEarlyKeyEventHandler(_onKey);
    WidgetsBinding.instance.removeObserver(this);
    if (!_calm.isCompleted) _calm.complete();
    _ticker.dispose();
    for (final value in [_time, _reveal, _shade, _opacity]) {
      value.dispose();
    }
    _art?.dispose();
    super.dispose();
  }

  Future<void> _begin() async {
    try {
      final settings = await SettingsService.getInstance();
      final mode = settings.read(SettingsService.openingMode);
      final still = WidgetsBinding.instance.platformDispatcher.accessibilityFeatures.disableAnimations;
      if (mode == OpeningMode.off || still || await widget.sound.isRestored()) return _finish();
      await _play(withSound: mode == OpeningMode.withSound);
    } catch (error, stackTrace) {
      // The app never fails because of its opening.
      appLogger.w('The app opens without its opening', error: error, stackTrace: stackTrace);
      _finish();
    }
  }

  Future<void> _replay({required bool withSound}) async {
    if (_playing) return;
    _calm = Completer();
    _time.value = _reveal.value = 0;
    _opacity.value = 1;
    _shade.value = 0;
    _pushedAt = _shownAt = _revealFrom = _fadeFrom = null;
    _skipped = _pageLoading = false;
    _isReplay = _playing = true;
    try {
      await _play(withSound: withSound);
    } catch (error, stackTrace) {
      appLogger.w('The opening cannot be shown', error: error, stackTrace: stackTrace);
      _finish();
    }
  }

  Future<void> _play({required bool withSound}) async {
    final art = await widget.loadArt();
    if (!mounted || !_playing) return art.dispose();
    setState(() {
      _art = art;
      _covering = true;
    });
    _showFirstFrame();
    // The first frame is a long one (see OpeningPainter). The clock starts once
    // it is on the screen.
    await WidgetsBinding.instance.endOfFrame;
    await WidgetsBinding.instance.waitUntilFirstFrameRasterized.timeout(_firstFramePatience, onTimeout: () {});
    if (!mounted || !_playing) return;
    if (withSound) widget.sound.play();
    _now = _skippedTime = 0;
    unawaited(_ticker.start().orCancel.catchError((Object _) {}));
  }

  void _onTick(Duration elapsed) {
    final now = _now = _skippedTime + elapsed.inMicroseconds / Duration.microsecondsPerSecond;
    _time.value = now;
    if (_isReplay) _shade.value = (now / 0.22).clamp(0.0, 1.0);
    if (now >= OpeningTimeline.calm && !_calm.isCompleted) _calm.complete();

    final fadeFrom = _fadeFrom;
    if (fadeFrom != null) {
      final left = 1 - (now - fadeFrom) / 0.4;
      if (left <= 0) return _finish();
      _opacity.value = left;
      return;
    }
    final revealFrom = _revealFrom;
    if (revealFrom != null) {
      final open = (now - revealFrom) / OpeningTimeline.revealLength;
      if (open >= 1) return _finish();
      _reveal.value = open;
      return;
    }
    if (now < OpeningTimeline.reveal && !_skipped) return;
    if (_isReplay || (_skipped && _pushedAt != null) || _isPageReady(now)) {
      _revealFrom = now;
    } else if (_pushedAt == null && (_skipped || now > OpeningTimeline.reveal + OpeningTimeline.patience)) {
      _fadeFrom = now;
    }
  }

  bool _isPageReady(double now) {
    final pushed = _pushedAt;
    if (pushed == null) return false;
    if (now - pushed > _loadPatience) return true;
    final shown = _pageLoading ? _shownAt : pushed;
    if (shown == null || now - shown < 0.1) return false;
    return now - shown > _picturePatience || PaintingBinding.instance.imageCache.pendingImageCount == 0;
  }

  void _onPushed() {
    if (_playing) _pushedAt ??= _now;
  }

  void _onPageShown() {
    if (_playing) _shownAt ??= _now;
  }

  void _skip() {
    if (!_playing || _skipped || _revealFrom != null || _fadeFrom != null) return;
    _skipped = true;
    widget.sound.stop();
    if (!_calm.isCompleted) _calm.complete();
    // Not begun yet: the app shows itself as if there were no opening.
    if (!_ticker.isActive) return _finish();
    // The logo is whole when it opens, wherever the opening was.
    final ahead = OpeningTimeline.reveal - _now;
    if (ahead <= 0) return;
    _now += ahead;
    _skippedTime += ahead;
    if (_pushedAt case final pushed?) _pushedAt = pushed + ahead;
    if (_shownAt case final shown?) _shownAt = shown + ahead;
  }

  void _finish() {
    if (!_calm.isCompleted) _calm.complete();
    _playing = false;
    _ticker.stop();
    if (mounted) {
      final art = _art;
      setState(() {
        _covering = false;
        _art = null;
      });
      // The picture on the screen is still drawn from it.
      if (art != null) WidgetsBinding.instance.addPostFrameCallback((_) => art.dispose());
    }
    _showFirstFrame();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_playing || state == AppLifecycleState.resumed || state == AppLifecycleState.inactive) return;
    widget.sound.stop();
    _finish();
  }

  @override
  Future<bool> didPopRoute() async {
    if (!_playing) return false;
    _skip();
    return true;
  }

  static final Set<LogicalKeyboardKey> _skipKeys = {
    LogicalKeyboardKey.enter,
    LogicalKeyboardKey.numpadEnter,
    LogicalKeyboardKey.space,
    LogicalKeyboardKey.escape,
    LogicalKeyboardKey.select,
    LogicalKeyboardKey.goBack,
    LogicalKeyboardKey.browserBack,
    LogicalKeyboardKey.gameButtonA,
    LogicalKeyboardKey.gameButtonB,
    LogicalKeyboardKey.arrowUp,
    LogicalKeyboardKey.arrowDown,
    LogicalKeyboardKey.arrowLeft,
    LogicalKeyboardKey.arrowRight,
  };

  /// Keeps the keys that press or move something from a page nobody sees yet.
  /// The others go on, so the volume keys and Alt+F4 still work.
  KeyEventResult _onKey(KeyEvent event) {
    if (!_playing || !_skipKeys.contains(event.logicalKey)) return KeyEventResult.ignored;
    if (event is KeyDownEvent) _skip();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final art = _art;
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.child,
          if (_covering)
            ExcludeSemantics(
              child: AnnotatedRegion<SystemUiOverlayStyle>(
                value: SystemUiOverlayStyle.light,
                child: Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: (_) => _skip(),
                  child: art == null
                      ? const ColoredBox(color: OpeningPainter.ground)
                      : ValueListenableBuilder(
                          valueListenable: _opacity,
                          builder: (context, opacity, child) => Opacity(opacity: opacity, child: child),
                          child: RepaintBoundary(
                            child: CustomPaint(
                              painter: OpeningPainter(
                                art: art,
                                time: _time,
                                reveal: _reveal,
                                shade: _shade,
                                sparks: !DevicePerformance.isReduced,
                              ),
                            ),
                          ),
                        ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Tells the opening when the first page lies over the screen the app starts
/// with.
class OpeningObserver extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute != null) AppOpening._current?._onPushed();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) => AppOpening._current?._onPushed();
}
