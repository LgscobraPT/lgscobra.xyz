import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../focus/dpad_navigator.dart';
import '../media/media_item.dart';
import '../media/media_kind.dart';
import '../media/media_server_client.dart';
import '../providers/companion_remote_provider.dart';
import '../providers/hidden_libraries_provider.dart';
import '../providers/libraries_provider.dart';
import '../providers/multi_server_provider.dart';
import '../screens/video_player/wakelock_controller.dart';
import '../screens/video_player_screen.dart';
import '../services/agent_control_service.dart';
import '../services/jellyfin_client.dart';
import '../services/music/music_playback_service.dart';
import '../services/playback_coordinator.dart';
import '../services/settings_service.dart';
import '../trailers/trailer_stage.dart';
import '../utils/app_logger.dart';
import '../utils/key_event_simulator.dart';
import '../utils/media_image_helper.dart';
import '../utils/media_navigation_helper.dart';
import '../utils/orientation_helper.dart';
import '../utils/platform_detector.dart';
import '../watch_together/providers/watch_together_provider.dart';
import '../widgets/hover_preview.dart';
import '../widgets/window_frame.dart';
import 'idle_watch.dart';
import 'scene_pool.dart';
import 'scene_reel.dart';
import 'scene_relief.dart';
import 'screensaver_note.dart';
import 'screensaver_view.dart';

/// Shows pictures of what is on the server when nobody has touched the app for
/// a while, and goes away at the first touch.
///
/// Wrap the profile's pages with it. It never comes over something that plays.
class Screensaver extends StatefulWidget {
  const Screensaver({super.key, required this.navigator, required this.child, @visibleForTesting this.nextScene});

  final GlobalKey<NavigatorState> navigator;
  final Widget child;
  final Future<Scene?> Function()? nextScene;

  static _ScreensaverState? _current;

  static bool get isShowing => _current?._showing ?? false;

  /// Shows it now, and keeps the screen on until someone is back.
  static void start() => unawaited(_current?._start(asked: true));

  /// Takes it away. False when it was not there.
  static bool wake() {
    if (!isShowing) return false;
    _current!._wake();
    return true;
  }

  @override
  State<Screensaver> createState() => _ScreensaverState();
}

class _ScreensaverState extends State<Screensaver> with TickerProviderStateMixin, WidgetsBindingObserver {
  static const _comes = Duration(milliseconds: 1400);
  static const _goes = Duration(milliseconds: 420);

  /// How many titles of each library to ask for at a time.
  static const _batch = 24;

  /// How often to look whether something else needs the screen.
  static const _check = Duration(milliseconds: 500);

  /// From then on only the hour is left. Nobody is there to see the rest.
  static const _restsAfter = Duration(minutes: 45);
  static const _restsAfterAsked = Duration(hours: 4);

  /// A mouse has to go this far: a knock on the table is nobody.
  static const _nudge = 8.0;
  static const _nudgeWithin = Duration(milliseconds: 700);

  /// Long enough to have wondered what that film was, in seconds.
  static const _noticed = 3.0;

  late final _idle = IdleWatch(after: () => _mayStart ? _wait : null, onIdle: () => unawaited(_start()));
  late final _cover = AnimationController(vsync: this, duration: _comes, reverseDuration: _goes);
  late final _fade = CurvedAnimation(parent: _cover, curve: Curves.easeInOut, reverseCurve: Curves.easeIn);
  final _wakelock = WakelockController();

  SceneReel? _reel;
  MediaServerClient? _client;
  Timer? _checks;
  Timer? _rest;
  bool _asked = false;
  bool _preparing = false;
  bool _showing = false;
  bool _resting = false;

  /// Counts the starts, so that one that took too long is recognised.
  int _turn = 0;

  /// The title that was on the screen when someone came back.
  MediaItem? _left;

  final Set<PhysicalKeyboardKey> _kept = {};

  /// Where the mouse is, since when, and where it stood before it moved.
  Offset? _mouse;
  Duration _mouseAt = Duration.zero;
  Offset? _stood;

  @override
  void initState() {
    super.initState();
    Screensaver._current = this;
    WidgetsBinding.instance.addObserver(this);
    FocusManager.instance.addEarlyKeyEventHandler(_onKey);
    KeyEventSimulatorController.interceptors.add(_onSimulatedKey);
    _idle.start();
  }

  @override
  void dispose() {
    if (Screensaver._current == this) Screensaver._current = null;
    WidgetsBinding.instance.removeObserver(this);
    FocusManager.instance.removeEarlyKeyEventHandler(_onKey);
    KeyEventSimulatorController.interceptors.remove(_onSimulatedKey);
    _idle.dispose();
    _checks?.cancel();
    _rest?.cancel();
    if (_showing) _giveBackScreen();
    _reel?.dispose();
    _fade.dispose();
    _cover.dispose();
    super.dispose();
  }

  Duration? get _wait => SettingsService.instanceOrNull?.read(SettingsService.screensaver).duration;

  /// Whether nobody would want it now, however long nothing was touched.
  bool get _mayStart =>
      !_showing &&
      !_preparing &&
      !agentControlEnabled &&
      !PlatformDetector.isAutomotive() &&
      (WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed) == AppLifecycleState.resumed &&
      // A screen reader would fall silent.
      !MediaQuery.accessibleNavigationOf(context) &&
      // Someone is about to type.
      MediaQuery.viewInsetsOf(context).bottom == 0 &&
      _isFree;

  /// Whether nothing plays and no dialog of the whole app waits for an answer.
  bool get _isFree =>
      VideoPlayerScreenState.activeGlobalKey == null &&
      !PlaybackCoordinator.instance.hasVideoSession &&
      !WakelockController.isHeld(except: _wakelock) &&
      !TrailerController.isAnyPlaying &&
      !HoverPreview.isHeard &&
      context.read<MusicPlaybackService?>()?.isPlaying != true &&
      // The film can start any moment.
      context.read<WatchTogetherProvider?>()?.isInSession != true &&
      // This device is the remote of another one.
      context.read<CompanionRemoteProvider?>()?.isDrivingRemoteSession != true &&
      (ModalRoute.of(context)?.isCurrent ?? true);

  Future<void> _start({bool asked = false}) async {
    if (_showing || _preparing || !mounted) return;
    final turn = ++_turn;
    _preparing = true;
    final reel = SceneReel(next: widget.nextScene ?? _sceneSource());
    final found = await reel.prepare();
    _preparing = false;
    // By itself it needs something to show. Asked for, the hour will do.
    if (!mounted || turn != _turn || (!found && !asked) || (asked ? !_isFree : !_mayStart)) {
      reel.dispose();
      // Not again with every look.
      if (mounted && !found) _idle.touch();
      return;
    }
    // A preview under the mouse would go on loading its film for hours.
    HoverPreview.dismiss();
    setState(() {
      _reel?.dispose();
      _reel = reel;
      _asked = asked;
      _showing = true;
      _resting = false;
      _left = null;
      _mouse = _stood = null;
    });
    _takeScreen();
    _checks = Timer.periodic(_check, (_) {
      if (!_isFree) _leave(note: false);
    });
    _rest = Timer(asked ? _restsAfterAsked : _restsAfter, () {
      setState(() => _resting = true);
      unawaited(_wakelock.setEnabled(false));
    });
    if (MediaQuery.disableAnimationsOf(context)) {
      _cover.value = 1;
    } else {
      unawaited(_cover.forward(from: 0));
    }
  }

  void _takeScreen() {
    WindowFrame.controlsVisible.value = false;
    if (_asked) unawaited(_wakelock.setEnabled(true));
    if (_hidesSystemBars) unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky));
  }

  void _giveBackScreen() {
    WindowFrame.controlsVisible.value = true;
    unawaited(_wakelock.setEnabled(false));
    // A film that took its place hides them itself.
    if (_hidesSystemBars && VideoPlayerScreenState.activeGlobalKey == null) {
      unawaited(OrientationHelper.restoreSystemUI());
    }
  }

  static bool get _hidesSystemBars => (Platform.isAndroid || Platform.isIOS) && !PlatformDetector.isTV();

  void _wake() => _leave(note: true);

  void _leave({required bool note}) {
    if (!_showing) return;
    _checks?.cancel();
    _rest?.cancel();
    final reel = _reel;
    final item = note && !_resting && !PlatformDetector.isTV() && reel != null && reel.now >= _noticed
        ? reel.shown.value?.item
        : null;
    setState(() => _showing = false);
    _giveBackScreen();
    unawaited(
      _cover.reverse().whenComplete(() {
        if (!mounted || _showing) return;
        setState(() {
          _reel?.dispose();
          _reel = null;
          // Where its name was, once that is gone.
          _left = item;
        });
      }),
    );
  }

  /// Goes to the page of [item], under the picture that fades.
  void _open(MediaItem item) {
    final context = widget.navigator.currentContext;
    if (context != null && context.mounted) unawaited(navigateToMediaItem(context, item));
  }

  Future<Scene?> Function() _sceneSource() {
    final client = _client = context
        .read<MultiServerProvider?>()
        ?.serverManager
        .visibleOnlineClients
        .values
        .whereType<JellyfinClient>()
        .firstOrNull;
    final hidden = context.read<HiddenLibrariesProvider?>()?.hiddenLibraryKeys ?? const <String>{};
    final libraries = [
      for (final library in context.read<LibrariesProvider?>()?.libraries ?? const [])
        if (library.kind == MediaKind.movie || library.kind == MediaKind.show)
          if (!library.hidden && !hidden.contains(library.globalKey)) library.id as String,
    ];
    if (client == null || libraries.isEmpty) return () async => null;
    final pool = ScenePool(fetch: () => client.fetchRandomTitles(libraries, limit: _batch));
    var turn = DateTime.now().minute;
    return () async {
      // One broken picture is no reason to stop.
      for (var attempt = 0; attempt < 4; attempt++) {
        final next = await pool.next();
        if (next == null || !mounted) return null;
        final scene = await _load(next.item, next.picture, client, turn);
        if (scene != null) {
          turn++;
          return scene;
        }
      }
      return null;
    };
  }

  Future<Scene?> _load(MediaItem item, String picture, MediaServerClient client, int turn) async {
    final size = MediaQuery.sizeOf(context);
    final pixelRatio = MediaImageHelper.artworkPixelRatio(context, imageType: ImageType.art);
    final url = MediaImageHelper.getOptimizedImageUrl(
      client: client,
      thumbPath: picture,
      maxWidth: size.width,
      maxHeight: size.height,
      pixelRatio: pixelRatio,
      imageType: ImageType.art,
    );
    if (url.isEmpty) return null;
    final (width, height) = MediaImageHelper.getMemCacheDimensions(
      displayWidth: (size.width * pixelRatio * 1.1).round(),
      displayHeight: (size.height * pixelRatio * 1.1).round(),
      imageType: ImageType.art,
    );
    final provider = MediaImageHelper.serverArtworkProvider(imageUrl: url, memWidth: width, memHeight: height);
    try {
      final image = await firstFrameOf(provider);
      if (image == null) return null;
      final relief = await SceneRelief.of(provider);
      return Scene(
        item: item,
        image: image,
        relief: relief,
        path: ScenePath.forTurn(turn, focus: relief.focus, upright: size.height > size.width),
      );
    } catch (error, stackTrace) {
      appLogger.d('Screensaver: a picture could not be read', error: error, stackTrace: stackTrace);
      return null;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) return _idle.touch();
    // Someone who asked for it may work in another window meanwhile.
    if (_asked && state == AppLifecycleState.inactive) return;
    _turn++;
    _leave(note: false);
  }

  /// Keys that do something outside the page: the volume, a picture of the
  /// screen, full screen. They neither wake it nor are they taken.
  static final Set<LogicalKeyboardKey> _passing = {
    LogicalKeyboardKey.audioVolumeUp,
    LogicalKeyboardKey.audioVolumeDown,
    LogicalKeyboardKey.audioVolumeMute,
    LogicalKeyboardKey.printScreen,
    LogicalKeyboardKey.f11,
  };

  /// These wake it, but are often the start of something else, like Alt+Tab.
  static final Set<LogicalKeyboardKey> _shared = {
    LogicalKeyboardKey.altLeft,
    LogicalKeyboardKey.altRight,
    LogicalKeyboardKey.controlLeft,
    LogicalKeyboardKey.controlRight,
    LogicalKeyboardKey.shiftLeft,
    LogicalKeyboardKey.shiftRight,
    LogicalKeyboardKey.metaLeft,
    LogicalKeyboardKey.metaRight,
  };

  /// The key that wakes it does nothing else, not even when it is let go.
  KeyEventResult _onKey(KeyEvent event) {
    if (event is KeyUpEvent) {
      return _kept.remove(event.physicalKey) ? KeyEventResult.handled : KeyEventResult.ignored;
    }
    if (event is KeyRepeatEvent) {
      return _kept.contains(event.physicalKey) ? KeyEventResult.handled : KeyEventResult.ignored;
    }
    _kept.remove(event.physicalKey);
    if (!_showing || _passing.contains(event.logicalKey)) return KeyEventResult.ignored;
    final item = _reel?.shown.value?.item;
    final opens = PlatformDetector.isTV() && event.logicalKey.isSelectKey && !_resting;
    _wake();
    if (_shared.contains(event.logicalKey)) return KeyEventResult.ignored;
    _kept.add(event.physicalKey);
    if (opens && item != null) _open(item);
    return KeyEventResult.handled;
  }

  bool _onSimulatedKey(KeyEvent event) => _onKey(event) == KeyEventResult.handled;

  void _onHover(PointerHoverEvent event) {
    final last = _mouse;
    if (_stood == null || event.timeStamp - _mouseAt > _nudgeWithin) _stood = last;
    _mouse = event.position;
    _mouseAt = event.timeStamp;
    final stood = _stood ??= event.position;
    if ((event.position - stood).distance > _nudge) _wake();
  }

  void _onDown(PointerDownEvent event) {
    // The app's own handler of this button asks for it with [Screensaver.wake].
    if (event.buttons & kBackMouseButton == 0) _wake();
  }

  @override
  Widget build(BuildContext context) {
    final reel = _reel;
    final left = _left;
    return Stack(
      fit: StackFit.expand,
      children: [
        AnimatedBuilder(
          animation: _cover,
          // Nothing under it has to move or be drawn while it is not seen.
          builder: (context, child) {
            final seen = !(_showing && _cover.isCompleted);
            return TickerMode(
              enabled: seen,
              child: Visibility.maintain(visible: seen, child: child!),
            );
          },
          child: widget.child,
        ),
        if (reel != null)
          Positioned.fill(
            child: IgnorePointer(
              ignoring: !_showing,
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: _onDown,
                onPointerHover: _onHover,
                onPointerSignal: (_) => _wake(),
                onPointerPanZoomStart: (_) => _wake(),
                child: MouseRegion(
                  cursor: _showing ? SystemMouseCursors.none : MouseCursor.defer,
                  child: ExcludeSemantics(
                    child: FadeTransition(
                      opacity: _fade,
                      child: ScreensaverView(reel: reel, client: _client, resting: _resting),
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (left != null)
          Positioned.fill(
            child: ScreensaverNote(
              key: ValueKey(left.globalKey),
              item: left,
              client: _client,
              onOpen: () => _open(left),
              onGone: () => setState(() => _left = null),
            ),
          ),
      ],
    );
  }
}
