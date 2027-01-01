import 'dart:math' as math;
import 'dart:typed_data';

import 'package:plezy/subtitle_sync/subtitle_cues.dart';
import 'package:plezy/subtitle_sync/voice_stretch.dart';

/// A film that only exists as its talk: a tone with the overtones and the
/// syllables of a voice where somebody speaks, over a soft noise.
class MadeUpFilm {
  MadeUpFilm({int seed = 1, this.seconds = 1500}) {
    final random = math.Random(seed);
    var at = 4.0;
    while (at < seconds - 8) {
      final length = 0.9 + random.nextDouble() * 2.6;
      lines.add((start: at, end: at + length));
      at += length + (random.nextInt(5) == 0 ? 4 + random.nextDouble() * 9 : 0.25 + random.nextDouble() * 1.4);
    }
  }

  final double seconds;
  final List<SubtitleCue> lines = [];

  Float32List sound(double start, double length) {
    final count = (math.min(length, seconds - start) * voiceSampleRate).floor();
    final sound = Float32List(math.max(count, 0));
    final noise = math.Random(start.round());
    for (var i = 0; i < sound.length; i++) {
      sound[i] = (noise.nextDouble() - 0.5) * 0.02;
    }
    for (final (n, line) in lines.indexed) {
      final pitch = 110 + n * 37 % 90;
      final from = math.max(((line.start - start) * voiceSampleRate).ceil(), 0);
      final to = math.min(((line.end - start) * voiceSampleRate).floor(), sound.length);
      for (var i = from; i < to; i++) {
        final t = i / voiceSampleRate + start - line.start;
        final syllable = math.pow(math.sin(math.pi * t * 4.3).abs(), 0.7);
        final turn = 2 * math.pi * pitch * (t + 0.004 * math.sin(t * 9));
        sound[i] +=
            0.16 *
            syllable *
            (math.sin(turn * 2) + math.sin(turn * 4) + 0.8 * math.sin(turn * 7) + 0.5 * math.sin(turn * 13));
      }
    }
    return sound;
  }

  VoiceStretch voices(double start, [double length = 90]) => VoiceStretch.listen(sound(start, length), start: start)!;

  /// The subtitles in a file, each line where [when] puts it.
  String srt(double Function(double time) when) {
    String time(double seconds) {
      final ms = (seconds * 1000).round();
      String two(int n) => '$n'.padLeft(2, '0');
      return '${two(ms ~/ 3600000)}:${two(ms ~/ 60000 % 60)}:${two(ms ~/ 1000 % 60)},${'${ms % 1000}'.padLeft(3, '0')}';
    }

    return [
      for (final (n, line) in lines.indexed)
        if (when(line.start) >= 0) '${n + 1}\n${time(when(line.start))} --> ${time(when(line.end))}\nLine $n\n',
    ].join('\n');
  }
}

/// A WAV file the way the server makes one: IMA ADPCM of one channel, with
/// lengths in its header that say nothing.
Uint8List adpcmWav(Float32List sound, {int blockSize = 1024}) {
  const steps = [
    7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31, 34, 37, 41, 45, 50, 55, 60, 66, 73, 80, 88, 97, //
    107, 118, 130, 143, 157, 173, 190, 209, 230, 253, 279, 307, 337, 371, 408, 449, 494, 544, 598, 658, 724, 796, //
    876, 963, 1060, 1166, 1282, 1411, 1552, 1707, 1878, 2066, 2272, 2499, 2749, 3024, 3327, 3660, 4026, 4428, 4871, //
    5358, 5894, 6484, 7132, 7845, 8630, 9493, 10442, 11487, 12635, 13899, 15289, 16818, 18500, 20350, 22385, 24623, //
    27086, 29794, 32767,
  ];
  const turns = [-1, -1, -1, -1, 2, 4, 6, 8];
  final perBlock = (blockSize - 4) * 2 + 1;
  final header = ByteData(20)
    ..setUint16(0, 0x11, Endian.little)
    ..setUint16(2, 1, Endian.little)
    ..setUint32(4, voiceSampleRate, Endian.little)
    ..setUint32(8, voiceSampleRate ~/ 2, Endian.little)
    ..setUint16(12, blockSize, Endian.little)
    ..setUint16(14, 4, Endian.little)
    ..setUint16(16, 2, Endian.little)
    ..setUint16(18, perBlock, Endian.little);
  List<int> chunk(String name, List<int> body) => [...name.codeUnits, body.length, 0, 0, 0, ...body];
  final bytes = BytesBuilder()
    ..add([...'RIFF'.codeUnits, 255, 255, 255, 255, ...'WAVE'.codeUnits])
    ..add(chunk('fmt ', header.buffer.asUint8List()))
    ..add(chunk('LIST', [1, 2, 3, 4]))
    ..add([...'data'.codeUnits, 255, 255, 255, 255]);
  var step = 0;
  for (var block = 0; (block + 1) * perBlock <= sound.length; block++) {
    int sample(int i) => (sound[block * perBlock + i] * 32767).round().clamp(-32768, 32767);
    var level = sample(0);
    final out = Uint8List(blockSize);
    out[0] = level & 255;
    out[1] = level >> 8 & 255;
    out[2] = step;
    for (var i = 1; i < perBlock; i++) {
      var away = sample(i) - level;
      var bits = 0;
      if (away < 0) {
        bits = 8;
        away = -away;
      }
      var size = steps[step], change = size >> 3;
      for (final bit in const [4, 2, 1]) {
        if (away >= size) {
          bits |= bit;
          away -= size;
          change += size;
        }
        size >>= 1;
      }
      level = (bits & 8 != 0 ? level - change : level + change).clamp(-32768, 32767);
      step = (step + turns[bits & 7]).clamp(0, 88);
      out[4 + (i - 1) ~/ 2] |= i.isOdd ? bits : bits << 4;
    }
    bytes.add(out);
  }
  return bytes.takeBytes();
}
