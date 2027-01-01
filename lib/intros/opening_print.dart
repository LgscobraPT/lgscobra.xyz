import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

/// What a few seconds of an opening sound like, small enough to keep: enough
/// to tell whether the next episode opens with the same song.
///
/// Every eighth of a second is one 32-bit word. Each bit says whether one band
/// of the sound, next to the band above it, got louder or quieter since the
/// word before. That survives another codec, volume or number of channels,
/// because none of them changes which notes are played (Haitsma and Kalker,
/// "A Highly Robust Audio Fingerprinting System", 2002). A word of zeros is
/// silence, which fits every song and so counts for none.
class OpeningPrint {
  const OpeningPrint(this.words);

  final Uint32List words;

  /// The sound asked of the server: one channel, one µ-law byte per sample.
  static const sampleRate = 8000;
  static const _hop = 1000;
  static const _frame = 4096;
  static const wordsPerSecond = sampleRate ~/ _hop;
  static const _bands = 33;
  static const _lowestHz = 300.0;
  static const _highestHz = 3000.0;

  /// Nothing shorter says anything.
  static const _leastWords = 3 * wordsPerSecond;

  /// The start of an opening is found a few seconds early or late.
  static const _mostShift = 5 * wordsPerSecond;

  /// The share of bits that may differ. Two songs differ in half of them.
  static const sameBelow = 0.37;

  /// Where in an opening of [length] to listen, and for how long. Not from the
  /// very start, which may still hold the end of the scene before it.
  static ({Duration offset, Duration length}) windowOf(Duration length) {
    final offset = Duration(milliseconds: math.min(5000, length.inMilliseconds ~/ 6));
    return (offset: offset, length: Duration(milliseconds: math.min(10000, (length - offset).inMilliseconds)));
  }

  /// Null when [sound] is too short, or silent for the most part.
  static OpeningPrint? of(Uint8List sound) {
    final frames = (sound.length - _frame) ~/ _hop + 1;
    if (frames - 1 < _leastWords) return null;
    final samples = Float64List(sound.length);
    for (var i = 0; i < sound.length; i++) {
      samples[i] = _linear[sound[i]];
    }
    final words = Uint32List(frames - 1);
    var before = Float64List(_bands);
    var now = Float64List(_bands);
    final re = Float64List(_frame), im = Float64List(_frame);
    var silent = 0;
    for (var f = 0; f < frames; f++) {
      var loudest = 0.0;
      for (var i = 0; i < _frame; i++) {
        final sample = samples[f * _hop + i];
        loudest = math.max(loudest, sample.abs());
        re[i] = sample * _window[i];
        im[i] = 0;
      }
      final isSilent = loudest < 0.004;
      if (isSilent) silent++;
      _transform(re, im);
      for (var b = 0; b < _bands; b++) {
        var energy = 0.0;
        for (var k = _edges[b]; k < _edges[b + 1]; k++) {
          energy += re[k] * re[k] + im[k] * im[k];
        }
        now[b] = math.log(energy / (_edges[b + 1] - _edges[b]) + 1e-9);
      }
      if (f > 0 && !isSilent) {
        var word = 0;
        for (var b = 0; b < _bands - 1; b++) {
          if (now[b] - now[b + 1] > before[b] - before[b + 1]) word |= 1 << b;
        }
        words[f - 1] = word;
      }
      (before, now) = (now, before);
    }
    return silent * 2 > frames ? null : OpeningPrint(words);
  }

  bool sameAs(OpeningPrint other) => differenceTo(other) < sameBelow;

  /// The share of bits that differ where the two fit best.
  double differenceTo(OpeningPrint other) {
    final a = words, b = other.words;
    final least = math.max(_leastWords, math.min(a.length, b.length) * 45 ~/ 100);
    var best = 1.0;
    for (var shift = -_mostShift; shift <= _mostShift; shift++) {
      final from = math.max(0, -shift), to = math.min(a.length, b.length - shift);
      var differing = 0, compared = 0;
      for (var i = from; i < to; i++) {
        if (a[i] == 0 || b[i + shift] == 0) continue;
        differing += _ones(a[i] ^ b[i + shift]);
        compared++;
      }
      if (compared >= least) best = math.min(best, differing / (32 * compared));
    }
    return best;
  }

  String encode() {
    final bytes = ByteData(words.length * 4);
    for (var i = 0; i < words.length; i++) {
      bytes.setUint32(i * 4, words[i], Endian.little);
    }
    return base64.encode(bytes.buffer.asUint8List());
  }

  static OpeningPrint? decode(String encoded) {
    try {
      final bytes = base64.decode(encoded);
      if (bytes.length < 4 * _leastWords || bytes.length % 4 != 0) return null;
      final data = ByteData.sublistView(bytes);
      return OpeningPrint(
        Uint32List.fromList([for (var i = 0; i < bytes.length; i += 4) data.getUint32(i, Endian.little)]),
      );
    } on FormatException {
      return null;
    }
  }

  static int _ones(int word) {
    var v = word - ((word >> 1) & 0x55555555);
    v = (v & 0x33333333) + ((v >> 2) & 0x33333333);
    v = (v + (v >> 4)) & 0x0f0f0f0f;
    return ((v * 0x01010101) >> 24) & 0xff;
  }

  /// µ-law (G.711) to -1..1.
  static final _linear = Float64List.fromList([
    for (var i = 0; i < 256; i++)
      () {
        final u = ~i & 0xff;
        final size = ((((u & 0x0f) << 3) + 0x84) << ((u >> 4) & 7)) - 0x84;
        return (u & 0x80 != 0 ? -size : size) / 32768;
      }(),
  ]);

  static final _window = Float64List.fromList([
    for (var i = 0; i < _frame; i++) 0.5 - 0.5 * math.cos(2 * math.pi * i / (_frame - 1)),
  ]);

  /// Where each band begins in the spectrum, as far apart for the ear.
  static final _edges = [
    for (var b = 0; b <= _bands; b++)
      (_lowestHz * math.pow(_highestHz / _lowestHz, b / _bands) * _frame / sampleRate).round(),
  ];

  static final _cos = Float64List.fromList([for (var i = 0; i < _frame ~/ 2; i++) math.cos(2 * math.pi * i / _frame)]);
  static final _sin = Float64List.fromList([for (var i = 0; i < _frame ~/ 2; i++) -math.sin(2 * math.pi * i / _frame)]);

  /// Fourier transform in place, for [_frame] values.
  static void _transform(Float64List re, Float64List im) {
    for (var i = 1, j = 0; i < _frame; i++) {
      var bit = _frame >> 1;
      for (; j & bit != 0; bit >>= 1) {
        j ^= bit;
      }
      j ^= bit;
      if (i < j) {
        final r = re[i], m = im[i];
        re[i] = re[j];
        im[i] = im[j];
        re[j] = r;
        im[j] = m;
      }
    }
    for (var size = 2; size <= _frame; size <<= 1) {
      final half = size >> 1, step = _frame ~/ size;
      for (var start = 0; start < _frame; start += size) {
        for (var k = 0; k < half; k++) {
          final c = _cos[k * step], s = _sin[k * step];
          final i = start + k, j = i + half;
          final r = re[j] * c - im[j] * s, m = re[j] * s + im[j] * c;
          re[j] = re[i] - r;
          im[j] = im[i] - m;
          re[i] += r;
          im[i] += m;
        }
      }
    }
  }
}
