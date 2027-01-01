import 'dart:math' as math;
import 'dart:typed_data';

import 'fourier.dart';

/// The rate of the sound that is asked for, enough for voices.
const int voiceSampleRate = 8000;

const int _hop = 256;
const int _frame = 512;

/// Seconds from one value of a curve to the next.
const double voiceStep = _hop / voiceSampleRate;

/// A few minutes of a film, as how much each moment sounds like someone
/// talking. Above zero is more than usual around it.
class VoiceStretch {
  VoiceStretch({required this.start, required this.coarse, required this.fine});

  /// Where in the film it begins, in seconds.
  final double start;

  /// Smoothed and told from everything that gives voices away, to find out
  /// which lines these are.
  final Float64List coarse;

  /// Follows the sound closely, to tell when a line begins.
  final Float64List fine;

  int get length => coarse.length;
  double get seconds => length * voiceStep;
  double get end => start + seconds;

  /// Null when there is not enough sound in it.
  static VoiceStretch? listen(Float32List sound, {required double start}) {
    final frames = (sound.length - _frame) ~/ _hop + 1;
    if (frames < 500) return null;
    final traits = _traits(sound, frames);
    return VoiceStretch(
      start: start,
      coarse: _curve(traits, _coarseWeights, smooth: 11),
      fine: _curve(traits, _fineWeights, smooth: 3),
    );
  }

  /// What tells a voice: level of five bands, how much of a tone there is,
  /// how the two bands of the vowels flicker, and how suddenly sounds start.
  ///
  /// How much each counts was measured on six films with known subtitles, from
  /// 1959 to 2012, and came out much alike for all of them.
  static const List<double> _coarseWeights = [0.039, 0.317, -0.426, 0.098, 0.312, 0.328, 0.429, 0.42, -0.069];
  static const List<double> _fineWeights = [-0.012, 0.504, -0.443, 0.128, 0.456, 0.452];

  static const List<(int, int)> _bands = [(90, 300), (300, 700), (700, 1500), (1500, 2500), (2500, 3700)];

  static List<Float64List> _traits(Float32List sound, int frames) {
    final fourier = Fourier(_frame);
    final window = Float64List(_frame);
    for (var i = 0; i < _frame; i++) {
      window[i] = 0.5 - 0.5 * math.cos(2 * math.pi * i / (_frame - 1));
    }
    int bin(int hertz) => (hertz * _frame / voiceSampleRate).ceil();
    final edges = [for (final (low, high) in _bands) (bin(low), bin(high))];
    final toneFrom = bin(80), toneTo = (1600 * _frame) ~/ voiceSampleRate;

    final levels = [for (final _ in _bands) Float64List(frames)];
    final tone = Float64List(frames);
    final re = Float64List(_frame), im = Float64List(_frame);
    final toneRe = Float64List(_frame), toneIm = Float64List(_frame);
    // Two frames at a time: one as the real and one as the imaginary part.
    for (var at = 0; at < frames; at += 2) {
      final both = at + 1 < frames;
      final a = at * _hop, b = a + _hop;
      for (var i = 0; i < _frame; i++) {
        re[i] = sound[a + i] * window[i];
        im[i] = both ? sound[b + i] * window[i] : 0;
      }
      fourier.forward(re, im);
      toneRe.fillRange(0, _frame, 0);
      toneIm.fillRange(0, _frame, 0);
      for (var band = 0; band < edges.length; band++) {
        final (from, to) = edges[band];
        var first = 0.0, second = 0.0;
        for (var k = from; k < to; k++) {
          final (p, q) = _powers(re, im, k);
          first += p;
          second += q;
        }
        levels[band][at] = math.log(first + 1e-5) / math.ln10;
        if (both) levels[band][at + 1] = math.log(second + 1e-5) / math.ln10;
      }
      for (var k = toneFrom; k <= toneTo; k++) {
        final (p, q) = _powers(re, im, k);
        toneRe[k] = toneRe[_frame - k] = p;
        toneIm[k] = toneIm[_frame - k] = q;
      }
      fourier.back(toneRe, toneIm);
      tone[at] = _toneOf(toneRe);
      if (both) tone[at + 1] = _toneOf(toneIm);
    }

    final starts = Float64List(frames);
    for (var i = 1; i < frames; i++) {
      for (final level in levels) {
        starts[i] += math.max(level[i] - level[i - 1], 0);
      }
    }
    return [...levels, tone, _flicker(levels[1]), _flicker(levels[2]), starts];
  }

  /// The power of both frames at [k].
  static (double, double) _powers(Float64List re, Float64List im, int k) {
    final a = re[k], b = im[k], c = re[_frame - k], d = im[_frame - k];
    final ar = (a + c) / 2, ai = (b - d) / 2, br = (b + d) / 2, bi = (c - a) / 2;
    return (ar * ar + ai * ai, br * br + bi * bi);
  }

  /// How well the sound repeats itself as often as a voice does.
  static double _toneOf(Float64List repeats) {
    var best = repeats[20];
    for (var i = 21; i < 100; i++) {
      if (repeats[i] > best) best = repeats[i];
    }
    return best / (repeats.first + 1e-4 * _frame);
  }

  static Float64List _flicker(Float64List level) {
    final mean = runningMean(level, 15);
    final squares = Float64List(level.length);
    for (var i = 0; i < level.length; i++) {
      squares[i] = level[i] * level[i];
    }
    final spread = runningMean(squares, 15);
    for (var i = 0; i < level.length; i++) {
      spread[i] = math.sqrt(math.max(spread[i] - mean[i] * mean[i], 0));
    }
    return spread;
  }

  static Float64List _curve(List<Float64List> traits, List<double> weights, {required int smooth}) {
    final curve = Float64List(traits.first.length);
    for (var t = 0; t < weights.length; t++) {
      final trait = withoutSlowChanges(runningMean(traits[t], smooth));
      var squares = 0.0, sum = 0.0;
      for (final value in trait) {
        squares += value * value;
        sum += value;
      }
      final mean = sum / trait.length;
      final weight = weights[t] / (math.sqrt(math.max(squares / trait.length - mean * mean, 0)) + 1e-3);
      for (var i = 0; i < curve.length; i++) {
        curve[i] += (trait[i] - mean) * weight;
      }
    }
    // Spread by one, so that stretches can be held against each other.
    var squares = 0.0;
    for (final value in curve) {
      squares += value * value;
    }
    final scale = 1 / (math.sqrt(squares / curve.length) + 1e-3);
    for (var i = 0; i < curve.length; i++) {
      curve[i] *= scale;
    }
    return curve;
  }
}

/// The mean of the [width] values around each one, fewer at the ends.
Float64List runningMean(Float64List values, int width) {
  final sums = Float64List(values.length + 1);
  for (var i = 0; i < values.length; i++) {
    sums[i + 1] = sums[i] + values[i];
  }
  final means = Float64List(values.length);
  final side = width ~/ 2;
  for (var i = 0; i < values.length; i++) {
    final from = math.max(i - side, 0), to = math.min(i + side + 1, values.length);
    means[i] = (sums[to] - sums[from]) / (to - from);
  }
  return means;
}

/// [values] against what is usual in the 24 seconds around them, so that a loud
/// scene counts no more than a quiet one.
Float64List withoutSlowChanges(Float64List values) {
  final slow = runningMean(values, 751);
  for (var i = 0; i < values.length; i++) {
    slow[i] = values[i] - slow[i];
  }
  return slow;
}
