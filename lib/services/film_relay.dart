import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../utils/app_logger.dart';
import '../utils/happy_eyeballs.dart';
import 'film_relay_server.dart';

/// A [FilmRelayServer] in an isolate of its own, so that a film coming in fast
/// never holds up the interface.
class FilmRelay {
  FilmRelay._(this.url, this._commands);

  /// Where the player finds the film.
  final String url;
  final SendPort _commands;

  /// For tests that look at the address the player gets.
  @visibleForTesting
  static bool debugDisabled = false;

  /// Null when it could not start: the player then goes to [url] itself.
  static Future<FilmRelay?> start(String url, {Map<String, String>? headers}) async {
    if (debugDisabled) return null;
    final source = Uri.tryParse(url);
    if (source == null || !(source.isScheme('http') || source.isScheme('https'))) return null;
    final answer = ReceivePort();
    Isolate? isolate;
    try {
      isolate = await Isolate.spawn(
        _run,
        (source, headers ?? const <String, String>{}, answer.sendPort),
        debugName: 'film relay',
        // A question that went wrong must not take the others down with it.
        errorsAreFatal: false,
        onError: answer.sendPort,
        onExit: answer.sendPort,
      );
      final started = await answer.first.timeout(const Duration(seconds: 2));
      if (started case (final String address, final SendPort commands)) return FilmRelay._(address, commands);
      appLogger.w('Film relay did not start');
    } catch (e) {
      appLogger.w('Film relay did not start (${e.runtimeType})');
    } finally {
      answer.close();
    }
    isolate?.kill(priority: Isolate.immediate);
    return null;
  }

  /// See [FilmRelayServer.warm].
  void warm(int offset, int length, {bool first = false}) => _commands.send((offset, length, first));

  void close() => _commands.send(null);
}

Future<void> _run((Uri, Map<String, String>, SendPort) start) async {
  final (source, headers, answer) = start;
  final commands = ReceivePort();
  final server = FilmRelayServer(
    source,
    headers: headers,
    client: HttpClient()..connectionFactory = happyEyeballsConnectionFactory,
  );
  try {
    answer.send(((await server.start()).toString(), commands.sendPort));
    await for (final command in commands) {
      if (command case (final int offset, final int length, final bool first)) {
        server.warm(offset, length, first: first);
      } else {
        break;
      }
    }
  } finally {
    commands.close();
    await server.close();
  }
}
