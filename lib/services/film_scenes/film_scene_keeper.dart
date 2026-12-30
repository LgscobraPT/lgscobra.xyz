import 'dart:async';
import 'dart:io' show Platform;
import 'dart:ui' as ui;

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';

import '../../mpv/mpv.dart';
import '../../utils/app_logger.dart';
import 'film_scene.dart';
import 'film_scene_store.dart';
import 'scene_look.dart';

/// Takes a small picture of the film every now and then while it plays, so
/// that a pause can show where the viewer came from.
///
/// The pictures come from what is on screen anyway: nothing is downloaded for
/// them. Where taking them would hold up the film, they are only taken while it
/// is paused.
class FilmSceneKeeper {
  FilmSceneKeeper({FilmSceneStore? store, required this.mayTake, this.keyframeBefore, bool? holdsUpFilm})
    : _store = store ?? FilmSceneStore.instance,
      _holdsUpFilm = holdsUpFilm ?? (Platform.isWindows || Platform.isLinux);

  /// A film wants a new scene this long after the last one, when a good moment
  /// comes, and this long after it in any case.
  static const Duration _soon = Duration(seconds: 12);
  static const Duration _late = Duration(seconds: 20);

  /// A keyframe is quick to go back to and mostly where a shot begins. A moment
  /// later the picture is clear of a fade.
  static const Duration _intoShot = Duration(milliseconds: 400);
  static const Duration _pastShotStart = Duration(milliseconds: 1700);

  /// After a pause, so that the film can go on at once if somebody wants it to.
  static const Duration _afterPause = Duration(milliseconds: 900);
  static const Duration _samePlace = Duration(seconds: 3);

  /// Black, or the same shot as before: soon there may be more to see.
  static const Duration _untilLight = Duration(seconds: 2);
  static const Duration _untilNextShot = Duration(seconds: 6);
  static const double _sameShot = 0.03;

  /// Somebody looking for a place jumps on within a moment, and that must not
  /// wait for a picture. Not longer, or a jump to a keyframe leaves no scene
  /// that is called by it.
  static const Duration _afterJump = Duration(milliseconds: 1200);

  /// Not every player says when the picture is there after a jump.
  static const Duration _landing = Duration(seconds: 5);

  static const int _most = 72;

  final FilmSceneStore _store;

  /// Whether the film is on screen and nothing else needs the player.
  final bool Function() mayTake;

  /// The last keyframe up to a position, where the film's index is known.
  final Duration? Function(Duration position)? keyframeBefore;

  /// The player can't get on with the film while it hands out a picture.
  final bool _holdsUpFilm;

  final List<StreamSubscription<Object?>> _subscriptions = [];
  Player? _player;
  String? _film;
  FilmSceneFolder? _folder;
  Timer? _pauseTimer;
  bool _taking = false;
  Future<void> _work = Future.value();

  /// Completes when the picture asked for last is kept, or not.
  @visibleForTesting
  Future<void> get settled => _work;

  /// When the last jump began, until its picture is on screen.
  DateTime? _jumped;
  DateTime? _notBefore;
  final _Toll _toll = _Toll();

  /// In order of time.
  List<FilmScene> get scenes => _folder?.scenes ?? const [];

  /// Changes whenever [scenes] does.
  final ValueNotifier<int> changes = ValueNotifier(0);

  /// Keeps to [player] and the film it plays; nulls when there is none.
  void follow(Player? player, String? film) {
    if (!identical(player, _player)) _listenTo(player);
    if (film == _film) return;
    _film = film;
    _folder = null;
    _notBefore = null;
    _toll.reset();
    changes.value++;
    if (film == null) return;
    unawaited(
      _store.open(film).then((folder) {
        if (_film != film) return;
        _folder = folder;
        changes.value++;
      }),
    );
  }

  void _listenTo(Player? player) {
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _subscriptions.clear();
    _pauseTimer?.cancel();
    _player = player;
    _jumped = null;
    _toll.reset();
    if (player == null) return;
    final streams = player.streams;
    _subscriptions.addAll([
      streams.position.listen(_onPosition),
      streams.playing.listen(_onPlaying),
      streams.playheadJump.listen((_) => _jumped = clock.now()),
      streams.playbackRestart.listen((_) {
        _jumped = null;
        _wait(_afterJump);
        _takeIfStill(_afterJump);
      }),
    ]);
  }

  /// The first picture of a film is slow to take, because the graphics card has
  /// to get ready for it. Right at the start that goes unnoticed.
  void getReady() {
    final position = _player?.state.position;
    if (_holdsUpFilm && position != null) _work = _take(position);
  }

  void _wait(Duration time) => _notBefore = clock.now().add(time);

  void _onPlaying(bool playing) {
    _pauseTimer?.cancel();
    if (!playing) _takeIfStill(_afterPause);
  }

  /// A pause is a scene as well, once it lasts, and so is every place that
  /// somebody looks at during it.
  void _takeIfStill(Duration wait) {
    _pauseTimer?.cancel();
    _pauseTimer = Timer(wait, () {
      final player = _player;
      if (player == null || player.state.playing || !_mayTakeFrom(player)) return;
      final position = player.state.position;
      if (_nearestTo(position) >= _samePlace) _work = _take(position);
    });
  }

  /// A jump reports where it is going before it is announced as one, with the
  /// old picture still on screen. The announcement is on its way by now.
  void _onPosition(Duration position) => scheduleMicrotask(() => _takeIfDue(position));

  void _takeIfDue(Duration position) {
    final player = _player;
    if (player == null || !player.state.playing || !_mayTakeFrom(player) || _toll.tooHigh) return;
    final notBefore = _notBefore;
    if (notBefore != null && clock.now().isBefore(notBefore)) return;
    final time = _dueAt(position);
    if (time != null) _work = _take(time);
  }

  bool _mayTakeFrom(Player player) {
    final state = player.state;
    if (_taking || _folder == null || state.buffering || state.completed) return false;
    if (_jumped case final jumped? when clock.now().difference(jumped) < _landing) return false;
    return mayTake();
  }

  /// The moment that a picture taken now stands for. Null while none is due.
  Duration? _dueAt(Duration position) {
    final nearest = _nearestTo(position);
    if (nearest < _soon) return null;
    final keyframe = keyframeBefore?.call(position);
    if (keyframe == null) return position;
    final since = position - keyframe;
    if (since >= _intoShot && since <= _pastShotStart) return keyframe;
    return nearest >= _late ? position : null;
  }

  Duration _nearestTo(Duration position) {
    var nearest = const Duration(days: 1);
    for (final scene in scenes) {
      final away = (scene.time - position).abs();
      if (away < nearest) nearest = away;
    }
    return nearest;
  }

  Future<void> _take(Duration time) async {
    final player = _player;
    final folder = _folder;
    if (player == null || _taking) return;
    _taking = true;
    final playing = player.state.playing;
    final watch = clock.stopwatch()..start();
    try {
      final picture = await player
          .capturePicture(longestSide: 384)
          .timeout(const Duration(seconds: 3), onTimeout: () => null);
      if (playing && _holdsUpFilm) _toll.add(watch.elapsed);
      if (picture == null) {
        _wait(_late);
        return;
      }
      final frame = SceneFrame.of(picture);
      final look = SceneLook.of(picture);
      if (folder == null || frame == null) {
        _wait(_untilLight);
        return;
      }
      if (_repeats(look, time)) {
        _wait(_untilNextShot);
        return;
      }
      final png = await _encode(picture);
      if (png == null || !identical(folder, _folder)) return;
      folder.add(time: time, png: png, aspect: picture.width / picture.height, look: look, frame: frame);
      for (final scene in scenesToDrop(time, folder.scenes, most: _most)) {
        folder.remove(scene);
      }
      changes.value++;
    } catch (error) {
      appLogger.d('No picture of this scene', error: error);
      _wait(_late);
    } finally {
      _taking = false;
    }
  }

  /// The scene before this one shows the same, not long ago.
  bool _repeats(SceneLook look, Duration time) {
    FilmScene? before;
    for (final scene in scenes) {
      if (scene.time >= time) break;
      before = scene;
    }
    return before != null &&
        time - before.time < const Duration(minutes: 1) &&
        before.look.differenceFrom(look) < _sameShot;
  }

  static Future<Uint8List?> _encode(PlayerPicture picture) async {
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(picture.rgba, picture.width, picture.height, ui.PixelFormat.rgba8888, done.complete);
    final image = await done.future;
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      return bytes == null ? null : Uint8List.sublistView(bytes);
    } finally {
      image.dispose();
    }
  }

  void dispose() {
    _listenTo(null);
    _film = null;
    _folder = null;
    changes.dispose();
  }
}

/// What taking pictures costs the film: the next one of its own, due every
/// 42 ms or so, can only be prepared once ours is taken. A little late is not
/// seen; one that is left out is.
class _Toll {
  /// Up to one picture of the film is waited for before ours is taken.
  static const Duration _average = Duration(milliseconds: 75);
  static const Duration _hopeless = Duration(milliseconds: 300);

  final List<Duration> _last = [];
  bool _started = false;

  bool tooHigh = false;

  void reset() {
    _last.clear();
    _started = false;
    tooHigh = false;
  }

  void add(Duration took) {
    // The graphics card was getting ready.
    if (!_started) {
      _started = true;
      return;
    }
    _last.add(took);
    if (_last.length > 4) _last.removeAt(0);
    final average = _last.fold(Duration.zero, (sum, time) => sum + time) ~/ _last.length;
    if (average <= (_last.length == 4 ? _average : _hopeless)) return;
    appLogger.i('Pictures of the scenes only while paused: they take ${average.inMilliseconds} ms');
    tooHigh = true;
  }
}
