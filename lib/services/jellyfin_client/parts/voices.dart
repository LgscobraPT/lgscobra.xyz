part of '../../jellyfin_client.dart';

/// The sound and the lines of a film, to hold one against the other.
mixin _JellyfinVoiceMethods on _JellyfinClientInternals, _JellyfinPlaybackMethods, _JellyfinLiveTvMethods
    implements VoiceSource {
  static int _voiceJobs = 0;

  @override
  Future<String> subtitleText(
    String itemId,
    MediaSubtitleTrack track, {
    String? sourceId,
    AbortController? abort,
  }) async {
    final path = track.key ?? _jellyfinSubtitleFallbackPath(itemId, sourceId ?? itemId, track);
    if (path == null) throw StateError('No address for these subtitles');
    // Subtitles inside a film are taken out of it the first time somebody asks
    // for them, which means reading all of it.
    final bytes = await _http.getBytes(
      _withApiKey(path),
      timeout: const Duration(minutes: 3),
      abort: abort,
      maxBytes: 32 << 20,
      throwOnError: true,
    );
    return utf8.decode(bytes, allowMalformed: true);
  }

  @override
  Future<Uint8List> voices(
    String itemId, {
    required double start,
    required double seconds,
    String? sourceId,
    int? audioStreamIndex,
    AbortController? abort,
  }) async {
    final session = 'voices-$itemId-${DateTime.now().millisecondsSinceEpoch}-${_voiceJobs++}';
    try {
      return await _http.getBytes(
        buildJellyfinVoicesUrl(
          baseUrl: connection.baseUrl,
          accessToken: connection.accessToken,
          tokenQueryParam: connection.dialect.tokenQueryParam,
          deviceId: connection.deviceId,
          itemId: itemId,
          playSessionId: session,
          mediaSourceId: sourceId,
          audioStreamIndex: audioStreamIndex,
          start: Duration(milliseconds: (start * 1000).round()),
        ),
        timeout: const Duration(seconds: 60),
        abort: abort,
        firstBytes: voiceBytes(seconds),
        throwOnError: true,
      );
    } finally {
      // The server would go on to the end of the film.
      unawaited(_stopActiveEncodings(session));
    }
  }
}
