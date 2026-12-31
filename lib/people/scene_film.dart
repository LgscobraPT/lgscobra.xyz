import 'dart:async';
import 'dart:ui' as ui;

import 'package:cached_network_image_ce/cached_network_image.dart' show FileInfo;
import 'package:flutter/foundation.dart';

import '../services/image_cache_service.dart';
import '../utils/app_logger.dart';
import 'scenes.dart';

/// What is at [url], kept on the device with the other pictures of the server.
Future<Uint8List> loadSceneFile(String url) async {
  final response = await PlexImageCacheManager.instance
      .getFileStream(url)
      .firstWhere((response) => response is FileInfo);
  return (response as FileInfo).file.readAsBytes();
}

/// A [Scene] as it runs: its first picture as soon as that is there, then the
/// scene. While the server is still cutting it, a small version stands in.
///
/// It runs only while someone who shows it calls [tick]; several may show the
/// same one.
class SceneFilm extends ChangeNotifier {
  SceneFilm({
    required this.scene,
    required this._source,
    this.isDraft = false,
    this.moves = true,
    this._load = loadSceneFile,
  }) {
    unawaited(_start());
  }

  final Scene scene;
  final SceneSource _source;

  /// Only the small version, for choosing.
  final bool isDraft;

  /// Whether to go past the first picture.
  final bool moves;
  final Future<Uint8List> Function(String url) _load;

  /// Later than this, the scene goes on from now instead of catching up.
  static const _late = Duration(milliseconds: 160);

  /// How long the scene may take before the small version is asked for.
  static const _patience = Duration(milliseconds: 1200);

  final Stopwatch _clock = Stopwatch()..start();
  ui.Image? _image;
  bool _isMoving = false;
  bool _failed = false;
  bool _gone = false;
  _Reel? _reel;
  _Reel? _better;
  ui.FrameInfo? _next;
  bool _decoding = false;
  Duration _due = Duration.zero;

  /// What to show now; null while there is nothing yet.
  ui.Image? get image => _image;
  bool get isMoving => _isMoving;

  /// Whether there is nothing to show, and will not be.
  bool get hasFailed => _failed;

  bool _isWanted() => !_gone;

  Future<void> _start() async {
    final still = _fetchStill();
    if (moves) {
      if (isDraft) {
        await _fetchReel(ScenePiece.draft(scene.at));
      } else {
        // Not there at once, so the server is only now cutting it.
        final waiting = Timer(_patience, () => unawaited(_fetchReel(ScenePiece.draft(scene.at), standsIn: true)));
        try {
          await _fetchReel(ScenePiece.loop(scene.at));
        } finally {
          waiting.cancel();
        }
      }
    }
    await still;
    if (_gone || _image != null || _reel != null) return;
    _failed = true;
    notifyListeners();
  }

  Future<void> _fetchStill() async {
    try {
      final url = await awaitScene(_source, scene.itemId, ScenePiece.still(scene.at), isWanted: _isWanted);
      if (url == null) return;
      final reel = await _Reel.read(await _load(url));
      final frame = await reel.codec.getNextFrame();
      reel.codec.dispose();
      if (_gone || _isMoving) {
        frame.image.dispose();
        return;
      }
      _show(frame.image);
    } catch (error, stackTrace) {
      appLogger.d('A scene has no first picture', error: error, stackTrace: stackTrace);
    }
  }

  Future<void> _fetchReel(String piece, {bool standsIn = false}) async {
    try {
      bool isWanted() => !_gone && !(standsIn && (_reel != null || _better != null));
      final url = await awaitScene(_source, scene.itemId, piece, isWanted: isWanted);
      if (url == null) return;
      final reel = await _Reel.read(await _load(url));
      if (!isWanted()) return reel.codec.dispose();
      if (_reel == null) {
        _reel = reel;
      } else {
        // Takes over where the scene begins again.
        _better = reel;
      }
      notifyListeners();
    } catch (error, stackTrace) {
      appLogger.d('A scene could not be shown', error: error, stackTrace: stackTrace);
    }
  }

  /// Goes on to the next picture when its time has come.
  void tick() {
    if (_reel == null || _gone) return;
    final next = _next;
    if (next == null) return unawaited(_decode());
    final now = _clock.elapsed;
    if (now < _due) return;
    _next = null;
    _due = (now - _due > _late ? now : _due) + next.duration;
    _isMoving = true;
    _show(next.image);
    unawaited(_decode());
  }

  Future<void> _decode() async {
    if (_decoding) return;
    _decoding = true;
    if (_better case final better? when _reel!.isAtStart) {
      _reel!.codec.dispose();
      _reel = better;
      _better = null;
    }
    final reel = _reel!;
    try {
      final frame = await reel.next();
      if (_gone) {
        frame.image.dispose();
      } else {
        _next = frame;
      }
    } catch (error, stackTrace) {
      appLogger.d('A scene stopped', error: error, stackTrace: stackTrace);
      if (!_gone) reel.codec.dispose();
      _reel = _better;
      _better = null;
    } finally {
      _decoding = false;
      if (_gone) reel.codec.dispose();
    }
  }

  void _show(ui.Image image) {
    _image?.dispose();
    _image = image;
    notifyListeners();
  }

  @override
  void dispose() {
    _gone = true;
    _image?.dispose();
    _image = null;
    _next?.image.dispose();
    _better?.codec.dispose();
    if (!_decoding) _reel?.codec.dispose();
    super.dispose();
  }
}

class _Reel {
  _Reel(this.codec);

  static Future<_Reel> read(Uint8List bytes) async =>
      _Reel(await ui.instantiateImageCodecFromBuffer(await ui.ImmutableBuffer.fromUint8List(bytes)));

  final ui.Codec codec;
  int _at = 0;

  bool get isAtStart => _at == 0;

  Future<ui.FrameInfo> next() async {
    final frame = await codec.getNextFrame();
    _at = (_at + 1) % codec.frameCount;
    return frame;
  }
}
