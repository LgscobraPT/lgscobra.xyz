import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../utils/app_logger.dart';
import '../utils/platform_detector.dart';
import 'film_light.dart';

/// What a [ClipPlayer] has to say about the piece it holds.
sealed class ClipNews {
  const ClipNews();
}

/// Where it is, and how much more of it is here already. [kbps] is what the
/// line to the server gives, 0 while that is not known.
class ClipAt extends ClipNews {
  const ClipAt({required this.position, required this.ahead, this.kbps = 0});

  final Duration position;
  final Duration ahead;
  final int kbps;
}

/// Width over height of its picture.
class ClipShape extends ClipNews {
  const ClipShape(this.aspect);

  final double aspect;
}

/// Its first picture is on the texture.
class ClipPicture extends ClipNews {
  const ClipPicture(this.position);

  final Duration position;
}

/// Whether it stands still until more has arrived.
class ClipWaiting extends ClipNews {
  const ClipWaiting({required this.waits});

  final bool waits;
}

/// The title is over, before the piece was.
class ClipEnded extends ClipNews {
  const ClipEnded();
}

class ClipBroken extends ClipNews {
  const ClipBroken(this.message);

  final String message;
}

class ClipLit extends ClipNews {
  const ClipLit(this.light);

  final LightField light;
}

/// Plays one piece of a title at a time, on a texture that moves with its page.
abstract class ClipPlayer {
  /// Told only about the piece that was opened last.
  void Function(ClipNews news)? onNews;

  /// The picture, filling the space it is given.
  Widget build(BuildContext context);

  /// Loads the piece of [length] from [start], [ahead] of it at first.
  Future<void> open(
    String url, {
    required Duration start,
    required Duration length,
    required Duration ahead,
    required bool play,
    required bool sound,
  });

  Future<void> play();
  Future<void> pause();

  /// Plays the piece from its start.
  Future<void> again();

  /// How much to have ready beyond what is shown.
  Future<void> keepAhead(Duration ahead);
  Future<void> setSound({required bool on});

  /// Lets go of the piece; the player can take another one.
  Future<void> close();
  Future<void> dispose();
}

/// The Android player behind a page (ClipPlayersPlugin.kt).
class TextureClipPlayer extends ClipPlayer {
  TextureClipPlayer._(this._id) {
    _all[_id] = this;
  }

  static bool get isSupported => Platform.isAndroid && !PlatformDetector.isTV();

  static const _channel = MethodChannel('com.plezy/clips');
  static final Map<int, TextureClipPlayer> _all = {};

  static Future<ClipPlayer> create() async {
    _channel.setMethodCallHandler(_onCall);
    return TextureClipPlayer._((await _channel.invokeMethod<int>('create'))!);
  }

  static Future<void> _onCall(MethodCall call) async {
    if (call.arguments case {'id': final int id, 'turn': final int turn, 'what': final String what}) {
      final player = _all[id];
      if (player == null || player._turn != turn) return;
      final news = _read(what, call.arguments as Map<Object?, Object?>);
      if (news != null) player.onNews?.call(news);
    }
  }

  static ClipNews? _read(String what, Map<Object?, Object?> news) {
    Duration time(String name) => Duration(milliseconds: (news[name] as num?)?.toInt() ?? 0);
    return switch (what) {
      'at' => ClipAt(position: time('position'), ahead: time('ahead'), kbps: news['kbps'] as int? ?? 0),
      'size' => ClipShape((news['aspect'] as num).toDouble()),
      'picture' => ClipPicture(time('position')),
      'waiting' => ClipWaiting(waits: news['waits'] == true),
      'ended' => const ClipEnded(),
      'error' => ClipBroken('${news['message']}'),
      'light' => ClipLit(
        LightField.fromBytes(news['rgb'] as Uint8List, columns: news['columns'] as int, rows: news['rows'] as int),
      ),
      _ => null,
    };
  }

  final int _id;
  int _turn = 0;

  Future<void> _tell(String what, [Map<String, Object?> more = const {}]) async {
    try {
      await _channel.invokeMethod<void>(what, {'id': _id, ...more});
    } on PlatformException catch (error) {
      appLogger.w('Clip player did not follow: $what', error: error);
      onNews?.call(ClipBroken('$error'));
    }
  }

  @override
  Widget build(BuildContext context) => Texture(textureId: _id, filterQuality: FilterQuality.medium);

  @override
  Future<void> open(
    String url, {
    required Duration start,
    required Duration length,
    required Duration ahead,
    required bool play,
    required bool sound,
  }) => _tell('open', {
    'turn': ++_turn,
    'url': url,
    'start': start.inMilliseconds,
    'length': length.inMilliseconds,
    'ahead': ahead.inMilliseconds,
    'play': play,
    'sound': sound,
  });

  @override
  Future<void> play() => _tell('play');

  @override
  Future<void> pause() => _tell('pause');

  @override
  Future<void> again() => _tell('again');

  @override
  Future<void> keepAhead(Duration ahead) => _tell('ahead', {'ahead': ahead.inMilliseconds});

  @override
  Future<void> setSound({required bool on}) => _tell('sound', {'on': on});

  @override
  Future<void> close() {
    // What is still on its way about it is of no interest any more.
    _turn++;
    return _tell('close');
  }

  @override
  Future<void> dispose() {
    _all.remove(_id);
    onNews = null;
    return _tell('release');
  }
}
