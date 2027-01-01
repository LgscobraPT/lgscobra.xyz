import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/painting.dart';

/// Brings the sheets of one film to this device, a few at a time.
///
/// A sheet is about a megabyte and a film has up to a dozen of them, while the
/// film itself needs the same line. So a mouse that runs along the whole bar
/// only brings the sheet it comes to rest on, and the others come when the
/// line is free.
class TrickplaySheets {
  TrickplaySheets({required this.count, required this._fetch});

  /// How long somebody has to stay on a sheet before it is asked for.
  static const Duration _rest = Duration(milliseconds: 80);

  /// A sheet that could not be had is left alone for this long.
  static const Duration _again = Duration(seconds: 30);

  /// After this many times only somebody who looks at it asks for it again.
  static const int _tries = 3;

  /// More at once would only slow down the one that somebody looks at.
  static const int _atOnce = 2;

  final int count;

  /// Hands out a sheet, from this device if it was there before.
  final Future<Uint8List> Function(int sheet) _fetch;

  final Map<int, Completer<Uint8List>> _waiting = {};
  final Map<int, Future<Uint8List>> _running = {};
  final Set<int> _here = {};
  final Map<int, ({DateTime at, int times})> _failed = {};
  int? _lookedAt;

  /// The one looked at has to wait for one of those on their way.
  bool _queued = false;
  Timer? _timer;

  /// Looked at together, the most important one first.
  List<int> _together = const [];
  Timer? _togetherTimer;
  bool _disposed = false;

  bool isHere(int sheet) => _here.contains(sheet);

  /// Somebody looks at [sheet]: it goes before all others. Unless [mayLoad],
  /// it only comes if it is on its way already.
  void look(int sheet, {bool mayLoad = true}) {
    if (_disposed) return;
    if (sheet != _lookedAt) {
      _lookedAt = sheet;
      _timer?.cancel();
      _timer = null;
      _queued = false;
    }
    if (!mayLoad || _queued || _timer != null || !_canBring(sheet)) return;
    _timer = Timer(_rest, () {
      _timer = null;
      _bringLookedAt();
    });
  }

  void _bringLookedAt() {
    _queued = _running.length >= _atOnce;
    if (!_queued) unawaited(_bring(_lookedAt!));
  }

  /// Somebody looks at all of [sheets] at once, the first one the most. They
  /// come in that order for as long as they are looked at, even to somebody who
  /// never comes to rest. None ends it.
  void lookAtAll(Set<int> sheets) {
    if (_disposed) return;
    _together = [...sheets];
    if (_together.isEmpty) {
      _togetherTimer?.cancel();
      _togetherTimer = null;
      return;
    }
    if (_togetherTimer != null || !_together.any(_canBring)) return;
    _togetherTimer = Timer(_rest, () {
      _togetherTimer = null;
      _bringTogether();
    });
  }

  void _bringTogether() {
    for (final sheet in _together) {
      if (_running.length >= _atOnce) return;
      if (_canBring(sheet)) unawaited(_bring(sheet));
    }
  }

  /// Completes once [sheet] is here, which may take until somebody looks at it
  /// again.
  Future<Uint8List> get(int sheet) {
    if (_disposed) return Future.error(StateError('The film is over'));
    if (_here.contains(sheet)) return _fetch(sheet);
    if (_running[sheet] case final running?) return running;
    if (_mustWait(sheet)) return Future.error(StateError('This sheet could not be had just now'));
    return (_waiting[sheet] ??= Completer<Uint8List>()).future;
  }

  /// Brings the missing sheet closest to [near], unless one is on its way.
  /// False once there is nothing left to bring.
  Future<bool> loadAhead(int near) async {
    if (_disposed) return false;
    if (_running.isNotEmpty) return true;
    final missing = [
      for (var sheet = 0; sheet < count; sheet++)
        if (!_here.contains(sheet) && (_failed[sheet]?.times ?? 0) < _tries) sheet,
    ];
    if (missing.isEmpty) return false;
    final ready = missing.where((sheet) => !_mustWait(sheet));
    if (ready.isEmpty) return true;
    // Of two equally close ones, the one still to be watched.
    int away(int sheet) => sheet >= near ? (sheet - near) * 2 : (near - sheet) * 2 + 1;
    final next = ready.reduce((a, b) => away(a) <= away(b) ? a : b);
    await _bring(next);
    return true;
  }

  bool _canBring(int sheet) =>
      !_disposed && !_here.contains(sheet) && !_running.containsKey(sheet) && !_mustWait(sheet);

  bool _mustWait(int sheet) {
    final failed = _failed[sheet];
    return failed != null && clock.now().difference(failed.at) < _again;
  }

  Future<void> _bring(int sheet) async {
    if (!_canBring(sheet)) return;
    final running = _fetch(sheet);
    _running[sheet] = running;
    try {
      final bytes = await running;
      _here.add(sheet);
      _failed.remove(sheet);
      _waiting.remove(sheet)?.complete(bytes);
    } catch (error, stackTrace) {
      _failed[sheet] = (at: clock.now(), times: (_failed[sheet]?.times ?? 0) + 1);
      _waiting.remove(sheet)?.completeError(error, stackTrace);
    } finally {
      unawaited(_running.remove(sheet));
      if (_queued) _bringLookedAt();
      _bringTogether();
    }
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _togetherTimer?.cancel();
    _together = const [];
    for (final waiting in _waiting.values) {
      waiting.completeError(StateError('The film is over'));
    }
    _waiting.clear();
  }
}

/// A sheet as a picture. It is there once [TrickplaySheets] has brought it.
class TrickplaySheetImage extends ImageProvider<TrickplaySheetImage> {
  const TrickplaySheetImage(this._sheets, this.sheet);

  final TrickplaySheets _sheets;
  final int sheet;

  @override
  Future<TrickplaySheetImage> obtainKey(ImageConfiguration configuration) =>
      // Synchronous, so that a picture that is in memory shows at once.
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(TrickplaySheetImage key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(codec: _codec(key, decode), scale: 1, debugLabel: 'Trickplay sheet $sheet');

  static Future<ui.Codec> _codec(TrickplaySheetImage key, ImageDecoderCallback decode) async {
    try {
      return await decode(await ui.ImmutableBuffer.fromUint8List(await key._sheets.get(key.sheet)));
    } catch (_) {
      // It may be there the next time.
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(key));
      rethrow;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is TrickplaySheetImage && identical(other._sheets, _sheets) && other.sheet == sheet;

  @override
  int get hashCode => Object.hash(identityHashCode(_sheets), sheet);
}
