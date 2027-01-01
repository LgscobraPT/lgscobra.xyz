import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../media/media_item.dart';
import '../media/media_server_client.dart';
import '../navigation/profile_navigation_scope.dart';
import '../services/settings_service.dart';
import '../utils/app_logger.dart';
import '../utils/platform_detector.dart';
import 'title_clip.dart';
import 'trailer_source.dart';
import 'trailer_view.dart';

/// Moves the picture of one title page: with a piece of the title itself where
/// the server has it, and with its trailer otherwise. The page shows it with a
/// [TrailerStage] and steers it from its buttons.
class TrailerController extends ChangeNotifier {
  TrailerController({this.onUnavailable, this.expectsTrailer = false});

  /// Called when someone asked for the trailer and none of them plays.
  final VoidCallback? onUnavailable;

  /// Whether the page most likely ends up with a trailer, so that the player
  /// for it can start while the page is still finding out which.
  final bool expectsTrailer;

  static bool get isSupported => TrailerView.isSupported && !PlatformDetector.isTV();

  /// How much of a film its page shows.
  static const clipLength = Duration(minutes: 1);

  /// How long a trailer may be black before the next one gets its turn. Many
  /// begin in the dark, while the still picture is up.
  static const _darkStart = Duration(seconds: 8);
  static const _darkMiddle = Duration(seconds: 5);
  static const _glance = Duration(milliseconds: 500);

  /// One at a time, also while one page slides over another.
  static TrailerController? _current;

  TitleClip? _clip;
  List<TrailerSource> _sources = const [];
  Future<List<TrailerSource>> Function()? _search;
  bool _searched = false;
  TrailerView? _view;
  Completer<void>? _ready;
  StreamSubscription<TrailerEvent>? _events;
  Timer? _delay;

  /// Counts what was asked of the trailer player, so that late answers to an
  /// earlier question are recognised.
  int _turn = 0;

  /// Counts the times a trailer said that it plays.
  int _watching = 0;
  bool _arrived = false;
  bool _asked = false;
  bool _held = false;
  bool _playing = false;
  bool _offered = false;
  bool _previewed = false;
  bool _hadItsTurn = false;
  bool _unavailable = false;
  bool _disposed = false;
  bool _sound = false;

  TrailerView? get view => _view;
  TitleClip? get clip => _clip;

  /// Whether the page has come to rest. mpv's picture stands in the window
  /// behind it and can't move along.
  bool get arrived => _arrived;

  bool get _clipPlaying {
    final clip = _clip;
    return _arrived && clip != null && clip.hasPicture.value && !clip.isOver;
  }

  /// Whether a moving picture is on screen.
  bool get isPlaying => _playing || _clipPlaying;

  /// The same for any page.
  static bool get isAnyPlaying => _current?.isPlaying ?? false;

  /// Whether that is the trailer, rather than a piece of the title.
  bool get isTrailerPlaying => _playing;

  /// Whether a trailer is on its way or playing.
  bool get isActive => _view != null;
  bool get hasSound => _sound;

  /// Whether a trailer button makes sense: something may still play.
  bool get canPlay => isSupported && !_unavailable && _sources.isNotEmpty;

  static bool get _startsByItself => SettingsService.instanceOrNull?.read(SettingsService.autoplayTrailers) ?? false;

  /// Shows a piece of [item] itself. It needs nothing but the server, so a page
  /// asks for it the moment it opens; what [offer] brings is then kept for the
  /// trailer button, or for when the piece doesn't play.
  void preview(MediaItem item, MediaServerClient? client) {
    if (_disposed || _previewed || _playing || _asked) return;
    if (client == null || !TitleClip.isSupported || !_startsByItself) return;
    _previewed = true;
    // A trailer on its way would take longer; it still gets its turn should
    // the piece not play.
    _delay?.cancel();
    _turn++;
    if (_hadItsTurn) unawaited(_closeView());
    _hadItsTurn = false;
    _sound = SettingsService.instance.read(SettingsService.trailerSound);
    _takeOver();
    final clip = _clip = TitleClip(item, client, size: ClipSize.page, muted: !_sound, length: clipLength);
    clip.addListener(_onClipChanged);
    unawaited(clip.start());
  }

  void _onClipChanged() {
    final clip = _clip;
    if (clip == null) return;
    if (clip.isStopped) {
      _closeClip();
      if (!clip.failed) {
        _hadItsTurn = true;
      } else if (_offered) {
        _startByItself(Duration.zero);
      }
    } else if (clip.hasPicture.value && _hadItsTurn && _view != null) {
      // The piece was there before the trailer.
      _turn++;
      unawaited(_closeView());
    } else if (clip.isStruggling && _offered) {
      // The trailer may be sooner. Whichever is first stays.
      _startByItself(Duration.zero);
    }
    notifyListeners();
  }

  /// Hands over what is known about the title's trailers. The first time, one
  /// starts by itself after [delay], if the person wants that and nothing else
  /// has. [search] is asked for more when none of [sources] plays.
  void offer(
    List<TrailerSource> sources, {
    Future<List<TrailerSource>> Function()? search,
    Duration delay = const Duration(milliseconds: 300),
  }) {
    if (_disposed || !isSupported) return;
    _sources = sources;
    _search = search ?? _search;
    if (_offered) return;
    _offered = true;
    if (_clip?.isStruggling ?? true) _startByItself(delay);
  }

  void _startByItself(Duration delay) {
    if (_hadItsTurn || !isSupported || !_startsByItself) return;
    _hadItsTurn = true;
    _sound = SettingsService.instance.read(SettingsService.trailerSound);
    _delay = Timer(delay, () => unawaited(_start()));
  }

  /// The page stands still from here on.
  void arrive() {
    if (_arrived || _disposed) return;
    _arrived = true;
    if (expectsTrailer && isSupported && _clip == null && !_unavailable && _startsByItself) _openView();
    notifyListeners();
  }

  /// Plays from the beginning because someone pressed the button.
  Future<void> play() async {
    _hadItsTurn = true;
    _asked = true;
    _sound = true;
    _closeClip();
    await _start();
  }

  void _takeOver() {
    if (!identical(_current, this)) _current?.stop();
    _current = this;
  }

  Future<void> _start() async {
    _delay?.cancel();
    if (_disposed) return;
    _takeOver();
    final turn = ++_turn;
    bool current() => !_disposed && turn == _turn;
    _playing = false;
    _searched = false;
    // The player gets going while the search is.
    final ready = _openView();
    if (ready == null) return _giveUp();
    var sources = _sources;
    if (sources.isEmpty) sources = await _searchMore();
    if (!current()) return;
    if (sources.isEmpty) return _giveUp();
    try {
      await ready;
    } catch (error) {
      appLogger.w('No web view for trailers', error: error);
      if (current()) _giveUp();
      return;
    }
    if (current()) await _load(sources);
  }

  /// Trailers that [_sources] doesn't have. Looks once for each start.
  Future<List<TrailerSource>> _searchMore() async {
    final search = _search;
    if (_searched || search == null) return const [];
    _searched = true;
    final known = _sources.toSet();
    try {
      return (await search()).where((source) => !known.contains(source)).toList();
    } catch (error) {
      appLogger.d('Trailer search failed', error: error);
      return const [];
    }
  }

  Future<void> _load(List<TrailerSource> sources) async {
    // Kept, so that the button is there to play them again.
    if (_sources.isEmpty) _sources = sources;
    await _run((view) => view.load(sources, muted: !_sound));
    if (_held) await _run((view) => view.pause());
  }

  /// Opens the trailer player unless it is open. Completes when it is ready
  /// for something to play, and is null where there is none.
  Future<void>? _openView() {
    if (_ready case final ready?) return ready.future;
    final view = TrailerView.create();
    if (view == null) return null;
    _view = view;
    final ready = _ready = Completer<void>();
    ready.future.ignore();
    _events = view.events.listen((event) => unawaited(_onEvent(view, ready, event)));
    notifyListeners();
    view.open().then<void>(
      (_) {},
      onError: (Object error) {
        if (!ready.isCompleted) ready.completeError(error);
      },
    );
    return ready.future;
  }

  Future<void> _onEvent(TrailerView view, Completer<void> ready, TrailerEvent event) async {
    if (_disposed || !identical(_view, view)) return;
    switch (event) {
      case TrailerEvent.ready:
        if (!ready.isCompleted) ready.complete();
      case TrailerEvent.playing:
        await _watch(view);
      case TrailerEvent.ended:
        stop();
      case TrailerEvent.failed:
        final turn = _turn;
        final more = await _searchMore();
        if (_disposed || turn != _turn) return;
        if (more.isEmpty) return _giveUp();
        await _load(more);
    }
  }

  /// Brings the trailer into sight once there is something to see: a web view
  /// can play a video and show black in its place.
  Future<void> _watch(TrailerView view) async {
    final watching = ++_watching;
    var dark = Duration.zero;
    while (true) {
      final lit = await view.hasPicture();
      if (_disposed || _held || watching != _watching || !identical(_view, view)) return;
      if (lit ?? true) {
        dark = Duration.zero;
        if (!_playing) {
          _closeClip();
          _playing = true;
          unawaited(_run((view) => view.show()));
          notifyListeners();
        }
        if (lit == null) return;
      } else if ((dark += _glance) > (_playing ? _darkMiddle : _darkStart)) {
        _playing = false;
        notifyListeners();
        return _run((view) => view.skip('black picture'));
      }
      await Future<void>.delayed(_glance);
      if (watching != _watching) return;
    }
  }

  void _giveUp() {
    if (_disposed) return;
    final asked = _asked;
    _unavailable = true;
    if (_clip != null) {
      // The piece may still come.
      _turn++;
      unawaited(_closeView());
      return notifyListeners();
    }
    stop();
    if (asked) onUnavailable?.call();
  }

  /// Back to the still picture.
  void stop() {
    _delay?.cancel();
    _turn++;
    _asked = false;
    if (identical(_current, this)) _current = null;
    _closeClip();
    unawaited(_closeView());
    if (!_disposed) notifyListeners();
  }

  void toggleSound() {
    _sound = !_sound;
    unawaited(SettingsService.instanceOrNull?.write(SettingsService.trailerSound, _sound) ?? Future.value());
    unawaited(_clip?.setMuted(!_sound));
    unawaited(_run((view) => view.setSound(_sound)));
    notifyListeners();
  }

  /// Pauses while nobody can see the picture.
  void hold(bool held) {
    if (held == _held) return;
    _held = held;
    unawaited(_clip?.hold(held));
    if (_view == null) return;
    if (held) _playing = false;
    unawaited(_run((view) => held ? view.pause() : view.play()));
    notifyListeners();
  }

  Future<void> _run(Future<void> Function(TrailerView view) action) async {
    final view = _view;
    if (view == null) return;
    try {
      await action(view);
    } catch (error) {
      appLogger.d('Trailer view did not follow', error: error);
    }
  }

  void _closeClip() {
    final clip = _clip;
    if (clip == null) return;
    _clip = null;
    _hadItsTurn = _hadItsTurn || !clip.failed;
    clip.removeListener(_onClipChanged);
    unawaited(clip.stop().whenComplete(clip.dispose));
  }

  Future<void> _closeView() async {
    final view = _view;
    _view = null;
    _ready = null;
    _playing = false;
    if (view == null) return;
    unawaited(_events?.cancel());
    _events = null;
    // The widget showing it has to be gone first.
    await WidgetsBinding.instance.endOfFrame;
    await view.dispose();
  }

  @override
  void dispose() {
    _disposed = true;
    stop();
    super.dispose();
  }
}

/// The big picture of a title page: [still], until the trailer has a picture.
class TrailerStage extends StatefulWidget {
  const TrailerStage({super.key, required this.controller, required this.scrollController, required this.still});

  final TrailerController controller;

  /// Scrolls the picture out of sight, which pauses the trailer.
  final ScrollController scrollController;
  final Widget still;

  @override
  State<TrailerStage> createState() => _TrailerStageState();
}

class _TrailerStageState extends State<TrailerStage> with RouteAware, WidgetsBindingObserver {
  RouteObserver<PageRoute<dynamic>>? _routes;
  Animation<double>? _entrance;
  bool _scrolledAway = false;
  bool _hidden = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.scrollController.addListener(_onScroll);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final routes = ProfileNavigationScope.maybeOf(context)?.routeObserver;
    final route = ModalRoute.of(context);
    if (route?.animation != _entrance || _entrance == null) {
      _entrance?.removeStatusListener(_onEntrance);
      _entrance = route?.animation?..addStatusListener(_onEntrance);
      if (_entrance?.isCompleted ?? true) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) widget.controller.arrive();
        });
      }
    }
    if (routes == _routes || route is! PageRoute) return;
    _routes?.unsubscribe(this);
    _routes = routes?..subscribe(this, route);
  }

  void _onEntrance(AnimationStatus status) {
    if (status.isCompleted) widget.controller.arrive();
  }

  @override
  void didUpdateWidget(TrailerStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scrollController == widget.scrollController) return;
    oldWidget.scrollController.removeListener(_onScroll);
    widget.scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.scrollController.removeListener(_onScroll);
    _entrance?.removeStatusListener(_onEntrance);
    _routes?.unsubscribe(this);
    super.dispose();
  }

  /// Another page, such as the film itself, takes over.
  @override
  void didPushNext() => widget.controller.stop();

  /// The page goes, and may fade on the way.
  @override
  void didPop() => widget.controller.stop();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Inactive is a window that lost the focus, still in plain sight.
    _hidden = state != AppLifecycleState.resumed && state != AppLifecycleState.inactive;
    _hold();
  }

  void _onScroll() {
    final scroll = widget.scrollController;
    final height = context.size?.height;
    if (!scroll.hasClients || height == null) return;
    _scrolledAway = scroll.offset > height * 0.7;
    _hold();
  }

  void _hold() => widget.controller.hold(_scrolledAway || _hidden);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.controller,
    builder: (context, _) {
      final controller = widget.controller;
      final view = controller.view;
      final clip = controller.arrived ? controller.clip : null;
      final playing = controller.isPlaying;
      return Stack(
        fit: StackFit.expand,
        children: [
          if (view != null)
            // Neither the mouse nor a finger is for the web page.
            IgnorePointer(
              child: ExcludeFocus(
                child: ExcludeSemantics(child: _picture(view, (_) => Builder(builder: view.build))),
              ),
            ),
          if (clip != null)
            _picture(clip, (size) {
              clip.box = size;
              return _StandingStill(
                scrollController: widget.scrollController,
                child: ClipPicture(clip: clip),
              );
            }),
          AnimatedOpacity(
            opacity: playing ? 0 : 1,
            // Back at once when it is cut short: the page behind is about to
            // go, or the picture is gone already.
            duration: playing || (clip?.isOver ?? false) ? TitleClip.fade : Duration.zero,
            child: widget.still,
          ),
        ],
      );
    },
  );

  /// An upright screen keeps the picture at the top instead of showing its
  /// middle third.
  Widget _picture(Object key, Widget Function(Size size) build) => LayoutBuilder(
    key: ObjectKey(key),
    builder: (context, constraints) {
      final height = math.min(constraints.maxHeight, constraints.maxWidth * 9 / 16);
      final picture = Align(
        alignment: Alignment.topCenter,
        child: SizedBox(width: constraints.maxWidth, height: height, child: build(Size(constraints.maxWidth, height))),
      );
      final background = Theme.of(context).scaffoldBackgroundColor;
      final short = height < constraints.maxHeight;
      return Stack(
        fit: StackFit.expand,
        children: [
          if (short) ColoredBox(color: background),
          picture,
          if (short)
            Align(
              alignment: Alignment.topCenter,
              child: SizedBox(
                height: height + 1,
                width: double.infinity,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [background.withValues(alpha: 0), background],
                      stops: const [0.72, 1],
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

/// Keeps [child] where it is on the screen while the page scrolls: the page
/// moves over mpv's picture, which could only follow a step behind.
class _StandingStill extends StatelessWidget {
  const _StandingStill({required this.scrollController, required this.child});

  final ScrollController scrollController;
  final Widget child;

  @override
  Widget build(BuildContext context) => ClipRect(
    child: AnimatedBuilder(
      animation: scrollController,
      child: child,
      builder: (context, child) => Transform.translate(
        offset: Offset(0, scrollController.hasClients ? scrollController.offset : 0),
        child: child,
      ),
    ),
  );
}
