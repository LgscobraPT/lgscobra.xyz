part of '../../jellyfin_client.dart';

/// A few seconds of an episode's sound, to tell one opening from another.
///
/// The server cuts it out of the file and makes it small, 8 kB a second, so a
/// slow line and a film of any size do not matter.
mixin _JellyfinIntroSoundMethods on _JellyfinClientInternals, _JellyfinLiveTvMethods implements IntroSound {
  @override
  Future<Uint8List?> soundOf(String itemId, {required Duration from, required Duration length}) async {
    if (dialect != MediaBrowserDialect.jellyfin) return null;
    // Of its own, so that stopping this leaves the film that plays alone.
    final session = 'intro-$itemId-${DateTime.now().microsecondsSinceEpoch}';
    final query = Uri(
      queryParameters: {
        'container': 'wav',
        'audioCodec': 'pcm_mulaw',
        'audioSampleRate': '${OpeningPrint.sampleRate}',
        'audioChannels': '1',
        // Without it the server writes a command its ffmpeg refuses.
        'audioBitRate': '${OpeningPrint.sampleRate * 8}',
        'startTimeTicks': '${from.inMicroseconds * 10}',
        'deviceId': connection.deviceId,
        'playSessionId': session,
      },
    ).query;
    try {
      return await _http.getFirstBytes(
        '/Audio/${_segment(itemId)}/stream?$query',
        length.inMilliseconds * OpeningPrint.sampleRate ~/ 1000,
        timeout: const Duration(seconds: 12),
      );
    } finally {
      // Left alone it would go on to the end of the episode.
      unawaited(_stopActiveEncodings(session));
    }
  }
}
