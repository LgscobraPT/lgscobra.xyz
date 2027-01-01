import 'dart:math' as math;
import 'dart:typed_data';

/// Ten seconds of a made-up song, as the server sends sound: one channel of
/// µ-law, 8000 samples a second.
Uint8List tune(int song, {double from = 0, double volume = 1, double noise = 0, double seconds = 10}) {
  const rate = 8000, scale = [0, 2, 3, 5, 7, 8, 10];
  final notes = math.Random(song), hiss = math.Random(99);
  // Three voices, each with its own rhythm and melody, and a few overtones.
  final voices = [
    for (final (octave, length) in [(220.0, 0.25 + song % 3 * 0.06), (440.0, 0.36), (110.0, 0.75)])
      (
        length: length,
        pitches: [
          for (var i = 0; i < 120; i++) octave * math.pow(2, (scale[notes.nextInt(7)] + 12 * notes.nextInt(2)) / 12),
        ],
      ),
  ];
  return Uint8List.fromList([
    for (var i = 0; i < seconds * rate; i++)
      () {
        final at = from + i / rate;
        var sample = 0.0;
        for (final (:length, :pitches) in voices) {
          final note = at ~/ length, since = at - note * length;
          for (var overtone = 1; overtone <= 4; overtone++) {
            sample += math.sin(2 * math.pi * pitches[note] * overtone * since) / overtone * math.exp(-4 * since) * 0.2;
          }
        }
        return _muLaw(sample * volume + (hiss.nextDouble() - 0.5) * noise);
      }(),
  ]);
}

int _muLaw(double sample) {
  final sign = sample < 0 ? 0x80 : 0;
  final size = math.min((sample.abs() * 32768).round(), 32635) + 0x84;
  var exponent = 7;
  for (var mask = 0x4000; size & mask == 0 && exponent > 0; mask >>= 1) {
    exponent--;
  }
  return ~(sign | exponent << 4 | (size >> (exponent + 3)) & 0x0f) & 0xff;
}
