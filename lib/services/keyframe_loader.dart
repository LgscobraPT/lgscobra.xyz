import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../media/keyframe_index.dart';
import '../utils/app_logger.dart';

const Duration _timeout = Duration(seconds: 15);

/// The keyframes of the film at [url], a stream or a downloaded file. Null when
/// they can't be told: skips then work as they would without. For
/// [beforeLarge] see [KeyframeIndex.read].
Future<KeyframeIndex?> loadKeyframes(
  String url, {
  Map<String, String>? headers,
  http.Client? client,
  Future<void> Function()? beforeLarge,
}) async {
  final uri = Uri.tryParse(url);
  if (uri == null) return null;
  final started = Stopwatch()..start();
  final connection = uri.isScheme('http') || uri.isScheme('https') ? client ?? http.Client() : null;
  RandomAccessFile? file;
  try {
    if (connection == null) {
      if (!uri.isScheme('file') && uri.hasScheme) return null;
      file = await File(uri.hasScheme ? uri.toFilePath() : url).open();
    }
    final index = await KeyframeIndex.read((offset, length) async {
      if (connection != null) return _readRange(connection, uri, headers, offset, length);
      final opened = file!;
      await opened.setPosition(offset);
      return opened.read(length);
    }, beforeLarge: beforeLarge);
    appLogger.d('Keyframes: ${index?.length ?? 'none'} in ${started.elapsedMilliseconds}ms');
    return index;
  } catch (e) {
    // The type only: a message can hold the address, and with it the token.
    appLogger.d('Keyframes not loaded (${e.runtimeType})');
    return null;
  } finally {
    connection?.close();
    await file?.close();
  }
}

Future<Uint8List> _readRange(http.Client client, Uri uri, Map<String, String>? headers, int offset, int length) async {
  final request = http.Request('GET', uri)
    ..headers.addAll({...?headers, 'Range': 'bytes=$offset-${offset + length - 1}'});
  final response = await client.send(request).timeout(_timeout);
  final bytes = BytesBuilder(copy: false);
  // A server that ignores the range would send the whole film.
  if (response.statusCode == HttpStatus.partialContent) {
    await for (final part in response.stream.timeout(_timeout)) {
      bytes.add(part);
      if (bytes.length >= length) break;
    }
  } else {
    await response.stream.listen(null).cancel();
  }
  return bytes.takeBytes();
}
