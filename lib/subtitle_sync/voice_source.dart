import 'dart:typed_data';

import '../media/media_source_info.dart';
import '../utils/media_server_http_client.dart';
import 'voice_stretch.dart';

/// A server that can send the sound of a film by itself, small enough to
/// listen in on a few minutes of it without holding up the film.
abstract interface class VoiceSource {
  /// The lines of [track] as a file, SRT, WebVTT or ASS.
  Future<String> subtitleText(String itemId, MediaSubtitleTrack track, {String? sourceId, AbortController? abort});

  /// [seconds] of the sound from [start] on, as [readVoiceSound] takes it.
  ///
  /// The server takes the main sound track, whichever one is on: it can't be
  /// asked for another. A dub speaks when the original does, so that will do.
  Future<Uint8List> voices(
    String itemId, {
    required double start,
    required double seconds,
    String? sourceId,
    AbortController? abort,
  });
}

/// How many bytes of IMA ADPCM hold [seconds] of sound, with room for what
/// stands before them.
int voiceBytes(double seconds) => 512 + (seconds * voiceSampleRate / 2 * 1.01).ceil();
