import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../navigation/profile_navigation_scope.dart';
import '../services/settings_service.dart';
import '../utils/app_logger.dart';
import '../utils/platform_detector.dart';
import 'trailer_source.dart';
import 'trailer_view.dart';

/// Plays the trailer of one title page. The page shows it with a
/// [TrailerStage] and steers it from its buttons.
class TrailerController extends ChangeNotifier {
  TrailerController({this.onUnavailable});

  /// Called when someone asked for the trailer and none of them plays.
  final VoidCallback? onUnavailable;

  static bool get isSupported => TrailerView.isSupported && !PlatformDetector.isTV();

  /// One at a time, also while one page slides over another.
  static TrailerController? _current;

  List<TrailerSource> _sources = const [];
  Future<List<TrailerSource>> Function()? _search;
  TrailerView? _view;
  StreamSubscription<TrailerEvent>? _events;
  Timer? _delay;
  bool _asked = false;
  bool _held = false;
  bool _playing = false;
  bool _offered = false;
  bool _unavailable = false;
  bool _disposed = false;
  bool _sound = false;

  TrailerView? get view => _view;

  /// Whether the moving picture is on screen.
  bool get isPlaying => _playing;

  /// Whether a trailer is on its way or playing.
  bool get isActive => _view != null;
  bool get hasSound => _sound;

  /// Whether a trailer button makes sense: something may still play.
  bool get canPlay => isSupported && !_unavailable && (_sources.isNotEmpty || isActive);

  /// Hands over what is known about the title. The first time, the trailer
  /// starts by itself after [delay], if the person wants that. [search] is
  /// asked for more when none of [sources] plays.
  void offer(
    List<TrailerSource> sources, {
    Future<List<TrailerSource>> Function()? search,
    Duration delay = const Duration(milliseconds: 700),
  }) {
    if (_disposed || !isSupported) return;
    _sources = sources;
    _search = search ?? _search;
    if (_offered) return;
    _offered = true;
    final settings = SettingsService.instanceOrNull;
    if (settings == null || !settings.read(SettingsService.autoplayTrailers)) return;
    _sound = settings.read(SettingsService.trailerSound);
    _delay = Timer(delay, () => unawaited(_start()));
  }

  /// Plays from the beginning because someone pressed the button.
  Future<void> play() async {
    _asked = true;
    _sound = true;
    await _start();
  }

  Future<void> _start() async {
    _delay?.cancel();
    await _close();
    if (_disposed) return;
    if (!identical(_current, this)) _current?.stop();
    _current = this;
    var sources = _sources;
    var searched = false;

    Future<bool> searchMore() async {
      final search = _search;
      if (searched || search == null) return false;
      searched = true;
      final known = _sources.toSet();
      final List<TrailerSource> more;
      try {
        more = await search();
      } catch (error) {
        appLogger.d('Trailer search failed', error: error);
        return false;
      }
      sources = more.where((source) => !known.contains(source)).toList();
      return sources.isNotEmpty;
    }

    if (sources.isEmpty && !await searchMore()) return _giveUp();
    if (_disposed || _current != this || _view != null) return;
    final view = _view = TrailerView.create();
    if (view == null) return _giveUp();
    bool current() => !_disposed && identical(_view, view);
    _events = view.events.listen((event) async {
      if (!current()) return;
      switch (event) {
        case TrailerEvent.ready:
          await _run((view) => view.load(sources, muted: !_sound));
          if (_held) await _run((view) => view.pause());
        case TrailerEvent.playing:
          if (_held) return;
          // Keep what turned out to work, so the button is there to replay it.
          if (_sources.isEmpty) _sources = sources;
          _playing = true;
          notifyListeners();
        case TrailerEvent.ended:
          stop();
        case TrailerEvent.failed:
          final more = await searchMore();
          if (!current()) return;
          if (!more) return _giveUp();
          await _run((view) => view.load(sources, muted: !_sound));
      }
    });
    notifyListeners();
    try {
      await view.open();
    } catch (error) {
      appLogger.w('No web view for trailers', error: error);
      if (current()) _giveUp();
    }
  }

  void _giveUp() {
    if (_disposed) return;
    final asked = _asked;
    _unavailable = true;
    stop();
    if (asked) onUnavailable?.call();
  }

  /// Back to the still picture.
  void stop() {
    _delay?.cancel();
    _asked = false;
    if (identical(_current, this)) _current = null;
    unawaited(_close());
    if (!_disposed) notifyListeners();
  }

  void toggleSound() {
    _sound = !_sound;
    unawaited(SettingsService.instanceOrNull?.write(SettingsService.trailerSound, _sound) ?? Future.value());
    unawaited(_run((view) => view.setSound(_sound)));
    notifyListeners();
  }

  /// Pauses while nobody can see the picture.
  void hold(bool held) {
    if (held == _held) return;
    _held = held;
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

  Future<void> _close() async {
    final view = _view;
    _view = null;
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
  static const _fade = Duration(milliseconds: 700);

  /// How much of the sides an upright screen may lose to a larger picture.
  static const _mostZoom = 1.25;

  RouteObserver<PageRoute<dynamic>>? _routes;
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
    if (routes == _routes || route is! PageRoute) return;
    _routes?.unsubscribe(this);
    _routes = routes?..subscribe(this, route);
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
    _routes?.unsubscribe(this);
    super.dispose();
  }

  /// Another page, such as the film itself, takes over.
  @override
  void didPushNext() => widget.controller.stop();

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
      final view = widget.controller.view;
      final playing = widget.controller.isPlaying;
      return Stack(
        fit: StackFit.expand,
        children: [
          if (view != null)
            // Neither the mouse nor a finger is for the web page.
            IgnorePointer(
              child: ExcludeFocus(child: ExcludeSemantics(child: _picture(view))),
            ),
          AnimatedOpacity(
            opacity: playing ? 0 : 1,
            // Back at once: the page behind is about to go.
            duration: playing ? _fade : Duration.zero,
            child: widget.still,
          ),
        ],
      );
    },
  );

  /// An upright phone keeps the picture at the top instead of showing its
  /// middle third.
  Widget _picture(TrailerView view) => LayoutBuilder(
    key: ObjectKey(view),
    builder: (context, constraints) {
      final height = math.min(constraints.maxHeight, constraints.maxWidth * 9 / 16 * _mostZoom);
      final picture = Align(
        alignment: Alignment.topCenter,
        child: SizedBox(
          width: constraints.maxWidth,
          height: height,
          child: Builder(builder: view.build),
        ),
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
