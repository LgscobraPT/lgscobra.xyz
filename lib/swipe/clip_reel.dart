import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../media/media_item.dart';
import '../services/jellyfin_client.dart';
import '../utils/app_logger.dart';
import 'clip_player.dart';
import 'film_light.dart';

enum ClipState {
  /// Only the still, until the piece is asked for.
  still,
  loading,
  playing,
  paused,

  /// Played to its end.
  over,

  /// Nothing of it plays here.
  failed,
}

/// The piece on one page.
class ReelClip extends ChangeNotifier {
  ReelClip._(this.title);

  final MediaItem title;

  ClipState get state => _state;
  ClipState _state = ClipState.still;

  /// Its picture, once [hasPicture].
  ClipPlayer? get player => _player;
  ClipPlayer? _player;
  bool get hasPicture => _hasPicture;
  bool _hasPicture = false;

  /// Whether the film is what one sees, and not the still.
  bool get showsFilm => _player != null && _hasPicture && _state != ClipState.over;
  double? get aspect => _aspect;
  double? _aspect;

  /// How much of the piece has been shown, from 0 to 1.
  final ValueNotifier<double> progress = ValueNotifier(0);

  PreviewStream? _stream;
  final Set<PreviewKind> _tried = {};

  /// Counts what was asked of it, so that late answers are recognised.
  int _turn = 0;
  Duration? _began;
  Duration _ahead = Duration.zero;
  Duration _shown = Duration.zero;
  Timer? _patience;
  Timer? _stalled;
  int _stalls = 0;
  bool _disposed = false;

  void _become(ClipState state) {
    if (_state == state) return;
    _state = state;
    _tell();
  }

  void _tell() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _patience?.cancel();
    _stalled?.cancel();
    progress.dispose();
    super.dispose();
  }
}

/// Plays a piece of the title one has swiped to, and has the next one ready.
///
/// The line to the server can be slow, and someone else may be watching a film
/// over it. So nothing loads while pages fly by, no piece loads much further
/// than it is watched, and the next one only while this one can spare it.
class ClipReel {
  ClipReel({
    required this.createPlayer,
    required this.streamsOf,
    this.onLight,
    this.onTooHeavy,
    this.settle = const Duration(milliseconds: 180),
  });

  final Future<ClipPlayer> Function() createPlayer;

  /// What there is to play of a title; what the server encodes takes no more
  /// than `smallKbps`.
  final Future<List<PreviewStream>> Function(MediaItem title, {required int smallKbps}) streamsOf;

  /// The colours of the picture on the page of a title, as it plays.
  final void Function(MediaItem title, LightField light)? onLight;

  /// A title two pages on, or further, that the line is too slow for.
  final void Function(MediaItem title)? onTooHeavy;

  /// How long a page has to stay before anything is loaded for it.
  final Duration settle;

  /// How much of a title there is to see.
  static const length = Duration(seconds: 45);

  /// What the page in front has ready beyond what is shown.
  static const _full = Duration(seconds: 10);

  /// What the next page has ready: enough to start at once.
  static const _taste = Duration(seconds: 3);

  /// With this much ready, the page in front can spare the line for the next.
  static const _comfort = Duration(seconds: 5);

  /// With less than this it needs the line for itself.
  static const _need = Duration(milliseconds: 1500);

  static const _patience = Duration(seconds: 12);
  static const _stall = Duration(seconds: 4);

  /// What is tried before anything is known about the line.
  static const _boldness = 5000;

  /// What the server encodes takes, by what the line gives.
  static const _small = [1500, 1000, 650, 400];

  /// What was measured is taken for true this long.
  static const _speedHolds = Duration(minutes: 1);

  static const _mostStreams = 40;

  final Map<String, ReelClip> _clips = {};
  final Map<String, Future<List<PreviewStream>>> _streams = {};
  final List<ClipPlayer> _idle = [];
  List<MediaItem> _titles = const [];
  int _index = 0;
  Timer? _settling;
  bool _open = true;
  bool _enabled = true;
  bool _sound = false;
  bool _disposed = false;
  ({int kbps, DateTime at})? _line;

  bool get sound => _sound;

  /// Whether pieces play at all; the pages keep their stills otherwise.
  bool get enabled => _enabled;

  /// The piece of [title]. Pages keep it no longer than they are around.
  ReelClip clipOf(MediaItem title) => _clips[title.globalKey] ??= ReelClip._(title);

  ReelClip? get _current => _index < _titles.length ? clipOf(_titles[_index]) : null;
  ReelClip? get _next => _index + 1 < _titles.length ? clipOf(_titles[_index + 1]) : null;

  /// The page with [titles] at [index] is in front.
  void show(List<MediaItem> titles, int index) {
    _titles = titles;
    _index = index;
    _settling?.cancel();
    final near = {
      for (var i = math.max(0, index - 1); i <= math.min(titles.length - 1, index + 1); i++) titles[i].globalKey,
    };
    for (final MapEntry(:key, :value) in _clips.entries.toList()) {
      if (!near.contains(key)) {
        _letGo(value);
        _clips.remove(key);
        // The page showing it may still be on its way out.
        scheduleMicrotask(value.dispose);
      } else if (value != _current) {
        unawaited(value._player?.pause());
        unawaited(value._player?.keepAhead(Duration.zero));
        if (value.state == ClipState.playing) value._become(ClipState.paused);
      }
    }
    final current = _current;
    if (current == null || !_plays) return;
    if (current._player != null) {
      _goOn(current);
    } else {
      _settling = Timer(settle, () => unawaited(_load(current)));
    }
  }

  /// More titles came, or some later ones changed places.
  set titles(List<MediaItem> titles) => _titles = titles;

  bool get _plays => _open && _enabled && !_disposed;

  /// Goes on with a piece that is loaded, or was left.
  void _goOn(ReelClip clip) {
    final player = clip._player!;
    unawaited(player.setSound(on: _sound));
    unawaited(player.keepAhead(_full));
    if (clip.state == ClipState.over) {
      unawaited(player.again());
    } else {
      unawaited(player.play());
    }
    clip._become(clip.hasPicture ? ClipState.playing : ClipState.loading);
    if (!clip.hasPicture) _waitFor(clip);
  }

  /// Pauses the piece in front, or goes on with it.
  void toggle() {
    final clip = _current;
    final player = clip?._player;
    if (clip == null || player == null || !_plays) return;
    if (clip.state == ClipState.playing) {
      unawaited(player.pause());
      clip._become(ClipState.paused);
    } else if (clip.state == ClipState.paused || clip.state == ClipState.over) {
      _goOn(clip);
    }
  }

  set sound(bool on) {
    _sound = on;
    unawaited(_current?._player?.setSound(on: on));
  }

  set enabled(bool enabled) {
    if (enabled == _enabled) return;
    _enabled = enabled;
    enabled ? show(_titles, _index) : _drop();
  }

  /// Lets go of everything that plays: another page, such as the film itself,
  /// needs the decoders and the line.
  void close() {
    _open = false;
    _drop();
  }

  void reopen() {
    if (_open) return;
    _open = true;
    show(_titles, _index);
  }

  void dispose() {
    _disposed = true;
    _drop();
    for (final clip in _clips.values) {
      clip.dispose();
    }
    _clips.clear();
  }

  void _drop() {
    _settling?.cancel();
    for (final clip in _clips.values) {
      _letGo(clip);
    }
    for (final player in _idle) {
      unawaited(player.dispose());
    }
    _idle.clear();
  }

  void _letGo(ReelClip clip) {
    clip._turn++;
    clip._patience?.cancel();
    clip._stalled?.cancel();
    clip._tried.clear();
    clip._stream = null;
    clip._began = null;
    clip._stalls = 0;
    clip._ahead = Duration.zero;
    clip._shown = Duration.zero;
    clip._hasPicture = false;
    if (clip._player case final player?) {
      clip._player = null;
      player.onNews = null;
      if (_disposed || !_open) {
        unawaited(player.dispose());
      } else {
        unawaited(player.close());
        _idle.add(player);
      }
    }
    clip._state = ClipState.still;
    clip._tell();
  }

  Future<List<PreviewStream>> _ask(MediaItem title) {
    final speed = _speed;
    // With room for its sound, and for getting ahead.
    final small = speed == null
        ? _small.first
        : _small.firstWhere((kbps) => kbps <= speed * 0.6, orElse: () => _small.last);
    final key = '${title.globalKey} $small';
    if (_streams.length >= _mostStreams && !_streams.containsKey(key)) _streams.remove(_streams.keys.first);
    return _streams[key] ??= () async {
      try {
        return await streamsOf(title, smallKbps: small);
      } catch (error) {
        appLogger.d('Swipe: nothing to play for "${title.title}"', error: error);
        unawaited(Future(() => _streams.remove(key)));
        return const <PreviewStream>[];
      }
    }();
  }

  /// What the line gives in kbps, if that was measured lately.
  int? get _speed => switch (_line) {
    (:final kbps, :final at) when DateTime.now().difference(at) <= _speedHolds => kbps,
    _ => null,
  };

  /// Whether the line is quick enough for something of [kbps].
  bool _carries(int? kbps) => kbps == null || (_speed == null ? kbps <= _boldness : kbps * 1.2 <= _speed!);

  /// Loads the first stream of [clip] that is worth trying. The server is only
  /// asked to encode for the page in front.
  Future<void> _load(ReelClip clip) async {
    final turn = ++clip._turn;
    final inFront = clip == _current;
    if (inFront) clip._become(ClipState.loading);
    final streams = await _ask(clip.title);
    if (turn != clip._turn || !_plays) return;
    final stream = streams
        .where(
          (stream) =>
              !clip._tried.contains(stream.kind) &&
              switch (stream.kind) {
                PreviewKind.trailer => true,
                PreviewKind.original => _carries(stream.kbps),
                PreviewKind.encoded => clip == _current,
              },
        )
        .firstOrNull;
    if (stream == null) {
      if (clip == _current) _fail(clip);
      return;
    }
    ClipPlayer player;
    try {
      player = clip._player ?? (_idle.isEmpty ? await createPlayer() : _idle.removeLast());
    } catch (error, stackTrace) {
      appLogger.w('Swipe: no player', error: error, stackTrace: stackTrace);
      if (turn == clip._turn) _fail(clip);
      return;
    }
    if (turn != clip._turn || !_plays) {
      _plays ? _idle.add(player) : unawaited(player.dispose());
      return;
    }
    clip
      .._player = player
      .._stream = stream
      .._tried.add(stream.kind)
      .._aspect = null
      .._began = null
      .._ahead = Duration.zero
      .._shown = Duration.zero
      .._stalls = 0;
    player.onNews = (news) => _hear(clip, player, news);
    final front = clip == _current;
    if (front) _waitFor(clip);
    clip._tell();
    await player.open(
      stream.url,
      start: stream.start,
      length: length,
      ahead: front ? _full : _taste,
      play: front,
      sound: front && _sound,
    );
  }

  void _waitFor(ReelClip clip) {
    clip._patience?.cancel();
    clip._patience = Timer(_patience, () => _giveUp(clip, 'no picture in time'));
  }

  void _hear(ReelClip clip, ClipPlayer player, ClipNews news) {
    if (clip._player != player) return;
    switch (news) {
      case ClipAt(:final position, :final ahead, :final kbps):
        if (kbps > 0 && clip._stream?.kind != PreviewKind.encoded) _line = (kbps: kbps, at: DateTime.now());
        clip._ahead = ahead;
        if (clip._began case final began?) {
          clip._shown = position - began;
          clip.progress.value = (clip._shown.inMilliseconds / length.inMilliseconds).clamp(0.0, 1.0);
          if (clip._shown >= length && clip.state == ClipState.playing) _finish(clip);
        }
        if (clip == _current) _share(clip);
      case ClipShape(:final aspect):
        clip._aspect = aspect;
        clip._tell();
      case ClipPicture(:final position):
        clip._patience?.cancel();
        clip._began ??= position;
        clip._hasPicture = true;
        if (clip.state == ClipState.loading) clip._state = ClipState.playing;
        clip._tell();
      case ClipWaiting(:final waits):
        clip._stalled?.cancel();
        if (!waits || !clip.hasPicture || clip.state != ClipState.playing) return;
        // Stopping once can happen. A second time, it is going to go on like that.
        clip._stalled = Timer(
          clip._stalls++ == 0 ? _stall : _stall ~/ 4,
          () => _giveUp(clip, 'the line does not keep up'),
        );
      case ClipEnded():
        clip.hasPicture ? _finish(clip) : _giveUp(clip, 'no picture in it');
      case ClipBroken(:final message):
        _giveUp(clip, message);
      case ClipLit(:final light):
        onLight?.call(clip.title, light);
    }
  }

  /// Gives the line to the next page while [clip] in front has enough.
  void _share(ReelClip clip) {
    final next = _next;
    if (next == null || clip.state != ClipState.playing && clip.state != ClipState.paused) return;
    final rest = length - clip._shown;
    final comfortable = clip._ahead >= (rest < _comfort ? rest : _comfort);
    if (comfortable) {
      if (next._player == null && next.state == ClipState.still && next._tried.isEmpty) {
        next._state = ClipState.loading;
        unawaited(_load(next));
        _lookFurther();
      } else {
        unawaited(next._player?.keepAhead(_taste));
      }
    } else if (clip._ahead < _need) {
      unawaited(next._player?.keepAhead(Duration.zero));
    }
  }

  /// Finds out about the titles after the next one, while there is still time
  /// to put another in their place.
  void _lookFurther() {
    for (var i = _index + 2; i <= _index + 3 && i < _titles.length; i++) {
      final title = _titles[i];
      _ask(title).then((streams) {
        final light = streams.any((stream) => stream.kind != PreviewKind.encoded && _carries(stream.kbps));
        final place = _titles.indexOf(title);
        if (!light && !_disposed && place > _index + 1) onTooHeavy?.call(title);
      });
    }
  }

  void _finish(ReelClip clip) {
    clip.progress.value = 1;
    unawaited(clip._player?.pause());
    clip._become(ClipState.over);
  }

  /// Goes on with something else than what [clip] is playing, if there is any.
  void _giveUp(ReelClip clip, String why) {
    clip._patience?.cancel();
    clip._stalled?.cancel();
    final stream = clip._stream;
    appLogger.i(
      'Swipe: "${clip.title.title}" (${stream?.kind.name}, ${stream?.kbps ?? '?'} of ${_line?.kbps ?? '?'} kbps) '
      'gave up: $why',
    );
    if (clip._shown >= const Duration(seconds: 15)) return _finish(clip);
    clip._hasPicture = false;
    if (clip == _current && _plays) {
      clip._become(ClipState.loading);
      clip._tell();
      unawaited(_load(clip));
    } else {
      // Tried again, in another way, when someone gets to it.
      _letGo(clip);
      if (stream != null) clip._tried.add(stream.kind);
    }
  }

  void _fail(ReelClip clip) {
    final player = clip._player;
    clip._player = null;
    clip._hasPicture = false;
    if (player != null) {
      player.onNews = null;
      unawaited(player.close());
      _idle.add(player);
    }
    clip._become(ClipState.failed);
    clip._tell();
  }
}
