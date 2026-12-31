import 'dart:io' show Platform;

import 'package:flutter/services.dart';

import '../utils/app_logger.dart';

/// The sound of the opening, played by the system itself: the app's players are
/// not there yet, and would take longer to start than the sound lasts.
///
/// The Windows runner and OpeningChannel.kt answer. Both start the sound where
/// the picture is by the time the speakers are ready.
class OpeningSound {
  const OpeningSound();

  static const _channel = MethodChannel('com.plezy/opening');

  static bool get isSupported => Platform.isWindows || Platform.isAndroid;

  void play() => _send('play');

  void stop() => _send('stop');

  /// Whether Android puts the app back as it was before it closed it, instead
  /// of somebody opening it.
  Future<bool> isRestored() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('isRestored') ?? false;
    } on Exception {
      return false;
    }
  }

  void _send(String method) {
    if (!isSupported) return;
    _channel.invokeMethod<void>(method).catchError((Object error, StackTrace stackTrace) {
      appLogger.d('The sound of the opening does not $method', error: error, stackTrace: stackTrace);
    });
  }
}
