import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../media/media_item.dart';
import '../media/media_server_client.dart';
import '../mpv/models.dart';
import '../mpv/player/player.dart';
import '../mpv/player/player_native.dart';
import '../mpv/video.dart';
import '../services/jellyfin_client.dart';
import '../utils/app_logger.dart';
import '../utils/platform_detector.dart';

/// How large a clip is shown, and what that asks of the player.
enum ClipSize {
  /// On a poster: a glance, which should not pull down a film.
  card({
    'scale': 'bilinear',
    'dscale': 'bilinear',
    'vd-lavc-fast': 'yes',
    'vd-lavc-skiploopfilter': 'nonref',
    'demuxer-max-bytes': '24MiB',
    'demuxer-readahead-secs': '6',
    'video-zoom': '0',
  }),

  /// Across a title page, where it runs for a while and has to stay smooth.
  page({
    'scale': 'bicubic_fast',
    'dscale': 'bilinear',
    'vd-lavc-fast': 'no',
    'vd-lavc-skiploopfilter': 'default',
    'demuxer-max-bytes': '64MiB',
    'demuxer-readahead-secs': '15',
  });

  const ClipSize(this._properties);

  final Map<String, String> _properties;
}

/// A piece of a title, or its trailer file, straight from the server.
///
/// mpv plays it in the window behind the interface: a [ClipPicture] opens the
/// view on it. There is one player for all clips, so a new one ends the one
/// before it, and a film ends them all.
class TitleClip extends ChangeNotifier {
  TitleClip(this._item, this._client, {required this.size, required this.muted, this.length});

  static bool get isSupported => PlatformDetector.isDesktopOS() && !PlatformDetector.isTV();

  /// Ends of the clips before this one.
  static Future<void> _previous = Future.value();
  static TitleClip? _current;

  /// How long to wait for a picture before leaving the still up for good.
  static const _patience = Duration(seconds: 8);

  /// The same while there is something else to try.
  static const _haste = Duration(seconds: 4);

  /// The same for what the server has to encode first.
  static const _encoding = Duration(seconds: 12);

  /// A picture that takes longer than this may be the first of many stops.
  static const _swift = Duration(seconds: 2);

  /// Playing for less than this doesn't count as having been shown.
  static const _glimpse = Duration(seconds: 15);

  /// The lightest original that was too heavy for the connection. Those like it
  /// aren't tried again in this session.
  static int? _tooHeavy;

  /// Longer than this without new pictures looks broken.
  static const _stall = Duration(milliseconds: 2500);

  /// The end of a clip, while the still comes back over it.
  static const fade = Duration(milliseconds: 700);

  final MediaItem _item;
  final MediaServerClient? _client;
  final ClipSize size;

  /// How much of a film to show; a trailer file plays to its end.
  final Duration? length;

  bool muted;
  final ValueNotifier<bool> hasPicture = ValueNotifier(false);
  Player? player;
  final List<StreamSubscription<void>> _subscriptions = [];
  List<PreviewStream> _known = const [];
  List<PreviewStream> _toTry = const [];
  PreviewStream? _stream;
  Duration? _began;

  /// Counts the streams tried, so that late news of an earlier one is
  /// recognised.
  int _turn = 0;
  int _stalls = 0;
  bool _struggling = false;
  Timer? _timeout;
  Timer? _stalled;
  Timer? _swiftness;
  Future<void>? _stopping;
  Size? _box;
  double? _frameAspect;
  bool _held = false;
  bool _over = false;
  bool _failed = false;
  bool _disposed = false;

  /// Whether the still is on its way back.
  bool get isOver => _over;
  bool get isStopped => _stopping != null;

  /// Whether the title itself doesn't play as it is, so that it takes the
  /// server a while to come up with something that does.
  bool get isStruggling => _struggling;

  /// Whether it ended without ever having shown something.
  bool get failed => _failed;

  bool get _fillsPage => size == ClipSize.page && !_held && !_over && _stopping == null;

  /// Fetches what a clip of [item] needs before anyone asks to see it.
  static void prepare(MediaItem item, MediaServerClient? client) {
    if (client is! JellyfinClient) return;
    unawaited(_ClipSources.of(item, client).then<void>((_) {}, onError: (Object _) {}));
    unawaited(_ClipEngine.acquire().then<void>((_) {}, onError: (Object _) {}));
    if (_current == null) _ClipEngine.release();
  }

  /// The native side holds one video player: a film takes it from here.
  static Future<void> _yieldTo(PlayerNative newcomer) async {
    if (_ClipEngine.owns(newcomer)) return;
    await _current?.stop();
    await _previous;
    await _ClipEngine.close();
  }

  /// Forgets the player: a test can't wait for what an earlier one started.
  /// To be called inside the test, where time is its own.
  @visibleForTesting
  static void debugReset() {
    _previous = Future.value();
    _current = null;
    _tooHeavy = null;
    _ClipSources._known.clear();
    _ClipEngine._ready = null;
    _ClipEngine._player = null;
    _ClipEngine._parked = null;
    _ClipEngine._closing = Future.value();
  }

  Future<void> start() async {
    final client = _client;
    if (client is! JellyfinClient) return _fail();
    // The picture of the page goes on while a card on it opens.
    if (size == ClipSize.card && (_current?._fillsPage ?? false)) return _fail();
    do {
      await _current?.stop();
      await _previous;
    } while (_current != null);
    if (_stopping != null) return;
    _current = this;
    try {
      final engine = _ClipEngine.acquire();
      _known = await _ClipSources.of(_item, client);
      _toTry = _known.where(_isWorthTrying).toList();
      final player = await engine;
      if (_stopping != null) return;
      this.player = player;
      _subscriptions
        ..add(player.streams.playbackRestart.listen((_) => unawaited(_showPicture(player))))
        ..add(
          player.streams.completed.listen((completed) {
            // A file without a picture is over before it has shown anything.
            if (completed) unawaited(hasPicture.value ? _finish() : _giveUp('no picture in it', broken: true));
          }),
        )
        ..add(player.streams.error.listen(_onError))
        ..add(player.streams.buffering.listen(_onBuffering));
      await Future.wait([_applySound(player), _ClipEngine.suit(player, size)]);
      await _tryNext();
    } catch (error, stackTrace) {
      appLogger.d('Clip unavailable', error: error, stackTrace: stackTrace);
      await _fail();
    }
  }

  bool _isWorthTrying(PreviewStream stream) => switch (stream.kind) {
    PreviewKind.trailer => true,
    PreviewKind.original => (stream.kbps ?? 0) < (_tooHeavy ?? double.infinity),
    // Nobody has asked a card for more than a glance.
    PreviewKind.encoded => size == ClipSize.page,
  };

  /// Plays the first of what is left to try.
  Future<void> _tryNext() async {
    final player = this.player;
    if (_stopping != null || player == null) return;
    if (_toTry.isEmpty) {
      // Next time may be different.
      _ClipSources.forget(_item);
      return _fail();
    }
    final stream = _stream = _toTry.removeAt(0);
    final turn = ++_turn;
    _timeout?.cancel();
    _stalled?.cancel();
    _swiftness?.cancel();
    _swiftness = Timer(_swift, () {});
    _stalls = 0;
    _frameAspect = null;
    _began = null;
    _struggling = stream.kind == PreviewKind.encoded;
    final patience = _struggling ? _encoding : (_toTry.isEmpty ? _patience : _haste);
    _timeout = Timer(patience, () => unawaited(_giveUp('no picture in time')));
    _tell();
    if (_ClipEngine.unpark(stream.url)) {
      // The title was playing on its poster a moment ago, and goes on here.
      if (!_held) await player.play();
      return _showPicture(player);
    }
    try {
      await player.open(Media(stream.url, start: stream.start), play: !_held);
    } catch (error) {
      if (turn == _turn) await _giveUp('$error', broken: true);
    }
  }

  /// Goes on with something else than what is playing now.
  Future<void> _giveUp(String why, {bool broken = false}) async {
    final (player, stream) = (this.player, _stream);
    if (_stopping != null || _over || player == null || stream == null) return;
    final turn = ++_turn;
    _timeout?.cancel();
    _stalled?.cancel();
    appLogger.i('Clip of "${_item.title}" (${stream.kind.name}, ${stream.kbps ?? '?'} kbps) gave up: $why');
    if (broken) {
      _known.remove(stream);
    } else if (stream.kind == PreviewKind.original) {
      await _weigh(player, stream);
    }
    if (hasPicture.value) {
      // The still comes back over it in the meantime.
      _over = true;
      _tell();
      await Future<void>.delayed(fade);
      if (_stopping != null) return;
      _over = false;
      hasPicture.value = false;
    }
    if (turn == _turn) await _tryNext();
  }

  /// Whether the connection is what holds [stream] up, rather than a disk that
  /// had to wake up. It is remembered as too heavy then.
  Future<bool> _weigh(Player player, PreviewStream stream) async {
    final kbps = stream.kbps;
    if (kbps == null) return false;
    try {
      final bytes = double.tryParse(await player.getProperty('cache-speed') ?? '') ?? 0;
      if (bytes <= 0 || bytes * 8 / 1000 >= kbps) return false;
      _tooHeavy = math.min(_tooHeavy ?? kbps, kbps);
      return true;
    } catch (error) {
      appLogger.d('Clip: speed unknown', error: error);
      return false;
    }
  }

  void _onError(PlayerError error) => unawaited(_giveUp(error.message, broken: true));

  Future<void> _showPicture(Player player) async {
    if (_stopping != null || _over || hasPicture.value || _frameAspect != null) return;
    final turn = _turn;
    _timeout?.cancel();
    _frameAspect = 0;
    final stream = _stream;
    final late = !(_swiftness?.isActive ?? true);
    // Better a small version now than this one with a stop every few seconds.
    if (late && stream?.kind == PreviewKind.original && _toTry.isNotEmpty && await _weigh(player, stream!)) {
      if (turn == _turn) await _giveUp('too heavy for the connection');
      return;
    }
    try {
      _frameAspect = double.tryParse(await player.getProperty('video-params/aspect') ?? '') ?? 0;
      await _applyZoom();
    } catch (error) {
      appLogger.d('Clip shape unknown', error: error);
    }
    if (_stopping != null || turn != _turn) return;
    final began = _began = player.currentPosition;
    if (length case final length? when stream?.kind != PreviewKind.trailer) {
      _subscriptions.add(
        player.streams.position.listen((position) {
          if (turn == _turn && position >= began + length) unawaited(_finish());
        }),
      );
    }
    // The decoder is ready a little before its first picture is on screen.
    _timeout = Timer(const Duration(milliseconds: 80), () {
      if (_stopping != null || turn != _turn) return;
      hasPicture.value = true;
      _tell();
    });
  }

  void _onBuffering(bool buffering) {
    _stalled?.cancel();
    if (!buffering || !hasPicture.value) return;
    // Stopping once can happen. A second time, it is going to go on like that.
    _stalled = Timer(_stalls++ == 0 ? _stall : _stall ~/ 5, () {
      final (player, began) = (this.player, _began);
      final shown = player == null || began == null ? Duration.zero : player.currentPosition - began;
      unawaited(shown < _glimpse ? _giveUp('the connection does not keep up') : _finish());
    });
  }

  /// Without sound there is no audio track to fetch and decode either.
  Future<void> _applySound(Player player) async {
    await player.setProperty('mute', muted ? 'yes' : 'no');
    await player.setProperty('aid', muted ? 'no' : 'auto');
  }

  Future<void> setMuted(bool muted) async {
    this.muted = muted;
    _tell();
    final player = this.player;
    if (player != null) await _applySound(player);
  }

  /// Stands still while nobody can see it.
  Future<void> hold(bool held) async {
    if (held == _held) return;
    _held = held;
    final player = this.player;
    if (player == null || _stopping != null) return;
    await (held ? player.pause() : player.play());
  }

  /// The space the clip has to fill.
  set box(Size box) {
    if (box == _box || box.isEmpty) return;
    _box = box;
    if ((_frameAspect ?? 0) > 0) unawaited(_applyZoom());
  }

  Future<void> _applyZoom() async {
    final (player, box, frame) = (this.player, _box, _frameAspect);
    if (player == null || box == null || frame == null) return;
    await player.setProperty('video-zoom', clipZoom(box: box, frameAspect: frame).toStringAsFixed(4));
  }

  /// Lets the still come back over the last pictures.
  Future<void> _finish() async {
    if (_over || _stopping != null) return;
    _over = true;
    _tell();
    await Future<void>.delayed(fade);
    await stop();
  }

  Future<void> _fail() {
    _failed = _stopping == null && !hasPicture.value;
    return stop();
  }

  Future<void> stop() => _stopping ??= _stop();

  Future<void> _stop() async {
    _timeout?.cancel();
    _stalled?.cancel();
    _swiftness?.cancel();
    final player = this.player;
    final url = _stream?.url;
    final hadPicture = hasPicture.value;
    this.player = null;
    if (!_disposed) hasPicture.value = false;
    // Whoever listens may ask whether it has stopped.
    scheduleMicrotask(_tell);
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    if (!identical(_current, this)) return;
    _current = null;
    if (player != null) {
      final done = (hadPicture && !_over && url != null ? _ClipEngine.park(player, url) : player.stop()).catchError((
        Object error,
      ) {
        appLogger.d('Clip did not stop cleanly', error: error);
      });
      _previous = done;
      await done;
    }
    if (_current == null) _ClipEngine.release();
  }

  void _tell() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    hasPicture.dispose();
    super.dispose();
  }
}

/// How far mpv zooms into a clip that already covers [box], as a power of two.
///
/// Films in a 16:9 frame often carry black bars of their own. Going in until a
/// cinema picture fills [box] by itself keeps those out of sight.
@visibleForTesting
double clipZoom({required Size box, required double frameAspect}) {
  if (frameAspect < 1.7 || frameAspect > 1.86) return 0;
  final covering = math.max(box.width, box.height * frameAspect);
  final withoutBars = math.max(box.width, box.height * cinemaAspect);
  return math.log(withoutBars / covering) / math.ln2;
}

/// The widest shape films commonly have.
const double cinemaAspect = 2.39;

/// The view on a [TitleClip] in the window behind the interface. Nothing
/// between it and the page may paint into a layer of its own, such as a fade.
class ClipPicture extends StatelessWidget {
  const ClipPicture({super.key, required this.clip});

  final TitleClip clip;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: clip,
    builder: (context, _) {
      final player = clip.player;
      if (player == null) return const SizedBox.expand();
      return Stack(
        fit: StackFit.expand,
        children: [
          Video(player: player, hasFirstFrame: clip.hasPicture, backgroundColor: const Color(0x00000000)),
          if (clip.hasPicture.value) const _VideoWindow(),
        ],
      );
    },
  );
}

/// Opens a hole in the interface: mpv draws in the window behind it.
class _VideoWindow extends LeafRenderObjectWidget {
  const _VideoWindow();

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderVideoWindow();
}

class _RenderVideoWindow extends RenderBox {
  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  void paint(PaintingContext context, Offset offset) {
    context.setWillChangeHint();
    context.canvas.drawRect(offset & size, Paint()..blendMode = BlendMode.clear);
  }
}

/// What each title plays, asked for once and kept while people browse.
abstract final class _ClipSources {
  static const _limit = 60;
  static final Map<String, Future<List<PreviewStream>>> _known = {};

  /// Where to start moves along with what has been watched.
  static String _keyOf(MediaItem item) => '${item.globalKey}@${item.viewOffsetMs}';

  static void forget(MediaItem item) => _known.remove(_keyOf(item));

  static Future<List<PreviewStream>> of(MediaItem item, JellyfinClient client) {
    final key = _keyOf(item);
    final known = _known.remove(key);
    if (known != null) return _known[key] = known;
    if (_known.length >= _limit) _known.remove(_known.keys.first);
    final source = client.resolvePreviewStreams(item);
    source.then<void>((_) {}, onError: (Object _) => _known.remove(key));
    return _known[key] = source;
  }
}

/// The mpv player behind the clips.
///
/// Starting one takes longer than anything else about a clip, so it starts
/// while the mouse is still resting on the poster and stays for the next one.
abstract final class _ClipEngine {
  static const _idle = Duration(seconds: 45);

  /// How long a clip that was left stays loaded: the page of its title opens
  /// within this time.
  static const _parking = Duration(milliseconds: 900);

  static Player? _player;
  static Future<Player>? _ready;
  static Future<void> _closing = Future.value();
  static Timer? _retirement;
  static ClipSize? _size;
  static ({String url, Timer leaving})? _parked;

  static Future<Player> acquire() {
    _retirement?.cancel();
    return _ready ??= _start();
  }

  /// Gives the player back; it goes if nobody asks for it again soon.
  static void release() {
    _retirement?.cancel();
    if (_ready != null) _retirement = Timer(_idle, () => unawaited(close()));
  }

  static bool owns(PlayerNative player) => identical(player, _player);

  /// Pauses [player] on what it plays, for [unpark] to go on with.
  static Future<void> park(Player player, String url) {
    _parked?.leaving.cancel();
    _parked = (
      url: url,
      leaving: Timer(_parking, () {
        _parked = null;
        player.stop().catchError((Object error) {
          appLogger.d('Clip did not stop cleanly', error: error);
        });
      }),
    );
    return player.pause();
  }

  /// Whether the player still holds [url]. Either way it is no longer parked.
  static bool unpark(String url) {
    final parked = _parked;
    _parked = null;
    parked?.leaving.cancel();
    return parked?.url == url;
  }

  static Future<Player> _start() async {
    await _closing;
    PlayerNative.beforeVideoCore = TitleClip._yieldTo;
    final player = _player = Player();
    _size = null;
    try {
      await player.setProperty('hwdec', 'auto-safe');
    } catch (_) {
      _ready = null;
      _player = null;
      _closing = _dispose(player);
      rethrow;
    }
    await _apply(player, const {
      'sid': 'no',
      'panscan': '1.0',
      // The nearest key frame will do, and it is there much sooner.
      'hr-seek': 'no',
      // A passing picture needs none of the film's own finesse.
      'cscale': 'bilinear',
      'deband': 'no',
      'demuxer-lavf-analyzeduration': '1',
      'demuxer-max-back-bytes': '1MiB',
    });
    return player;
  }

  /// Makes [player] ready for a clip of [size].
  static Future<void> suit(Player player, ClipSize size) async {
    if (size == _size) return;
    _size = size;
    await _apply(player, size._properties);
  }

  static Future<void> _apply(Player player, Map<String, String> properties) => Future.wait([
    for (final MapEntry(:key, :value) in properties.entries)
      player.setProperty(key, value).catchError((Object error) {
        appLogger.d('Clip: $key not applied', error: error);
      }),
  ]);

  static Future<void> close() {
    _retirement?.cancel();
    _parked?.leaving.cancel();
    _parked = null;
    final ready = _ready;
    if (ready == null) return _closing;
    _ready = null;
    return _closing = ready.then<void>((player) {
      if (identical(_player, player)) _player = null;
      return _dispose(player);
    }, onError: (Object _) {});
  }

  static Future<void> _dispose(Player player) => player.dispose().catchError((Object error) {
    appLogger.w('Clip player did not close cleanly', error: error);
  });
}
