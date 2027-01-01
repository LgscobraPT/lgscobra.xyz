import 'dart:math' as math;
import 'dart:typed_data';

import 'package:collection/collection.dart';

import 'fourier.dart';
import 'subtitle_cues.dart';
import 'subtitle_fit.dart';
import 'voice_stretch.dart';

/// What [matchSubtitles] found out.
class SubtitleMatch {
  const SubtitleMatch({required this.fit, required this.sureness, required this.lines});

  final SubtitleFit fit;

  /// How far this stands out from the next best place for the subtitles.
  final double sureness;

  /// How many lines there were to go by.
  final int lines;

  /// On six films and a few thousand tries, subtitles of another film never got
  /// past 6 but once in two hundred, and the right ones were seldom below 10.
  static const double enough = 7;

  bool get isSure => sureness >= (fit.isSteady ? enough : enough + 1) && lines >= 15;
}

/// How much sound one stretch has, in seconds.
const double stretchSeconds = 90;

/// How far off subtitles can be and still be found.
const double _reach = 60;
final int _lags = _reach ~/ voiceStep;

/// Speeds a film can have against its subtitles: films at 24 pictures a second
/// run at 25 in Europe and at 23.976 on American discs.
const List<double> _otherRates = [25 / 23.976, 23.976 / 25, 25 / 24, 24 / 25, 24 / 23.976, 23.976 / 24];

/// Part of a film, in seconds.
typedef Part = ({double start, double seconds});

/// Where in the film to listen first: [count] stretches spread over all of it,
/// each where the subtitles have much to compare, with the one around [near] in
/// front.
List<Part> chooseStretches(List<SubtitleCue> cues, {required double length, required int count, double near = 0}) {
  final room = length - stretchSeconds;
  if (room <= 0) return [(start: 0, seconds: length)];
  // A line says the most when it is quiet before it.
  final told = <(double, double)>[];
  var before = double.negativeInfinity;
  for (final cue in cues) {
    told.add((cue.start, math.min(cue.start - before, 1.5) * math.min(cue.end - cue.start, 2)));
    before = cue.end;
  }
  final chosen = <double>[];
  for (var part = 0; part < count; part++) {
    final from = room * part / count, to = room * (part + 1) / count;
    var best = from, most = -1.0;
    for (var at = from; at <= to; at += 10) {
      var sum = 0.0;
      for (final (start, worth) in told) {
        if (start >= at - 15 && start < at + stretchSeconds + 15) sum += worth;
      }
      if (sum > most) {
        most = sum;
        best = at;
      }
    }
    chosen.add(best);
  }
  double away(double start) => math.max(math.max(start - near, near - start - stretchSeconds), 0);
  chosen.sort((a, b) => away(a).compareTo(away(b)));
  return [for (final start in chosen) (start: start, seconds: stretchSeconds)];
}

/// What was not listened to yet between [from] and [to], in parts of two
/// minutes or so.
List<Part> unheardParts(List<VoiceStretch> stretches, {required double from, required double to}) {
  final heard = [...stretches]..sort((a, b) => a.start.compareTo(b.start));
  final parts = <Part>[];
  void add(double start, double end) {
    // A few seconds on their own say nothing.
    if (end - start < 30) return;
    final count = ((end - start) / 150).ceil();
    for (var i = 0; i < count; i++) {
      parts.add((start: start + (end - start) * i / count, seconds: (end - start) / count));
    }
  }

  var at = from;
  for (final stretch in heard) {
    if (stretch.start >= to) break;
    add(at, math.min(stretch.start, to));
    at = math.max(at, stretch.end);
  }
  add(at, to);
  return parts;
}

/// Moves [cues] until they go with the voices in [stretches]. Null when there
/// is nothing to compare.
SubtitleMatch? matchSubtitles(List<SubtitleCue> cues, List<VoiceStretch> stretches) {
  if (cues.length < 5 || stretches.isEmpty) return null;
  final heard = [...stretches]..sort((a, b) => a.start.compareTo(b.start));
  final correlators = <int, _Correlator>{};
  List<_Trace> traces(double rate) => [
    for (final stretch in heard)
      for (final (from, to) in _blocks(stretch))
        (correlators[to - from] ??= _Correlator(to - from)).run(stretch, from, cues, rate),
  ];

  SubtitleMatch match(List<SubtitleFitPiece> pieces, double sureness) {
    final fit = SubtitleFit(pieces);
    bool isHeard(SubtitleCue cue) {
      final shown = fit.shownAt(cue.start);
      return heard.any((stretch) => shown >= stretch.start && shown < stretch.end);
    }

    return SubtitleMatch(fit: fit, sureness: sureness, lines: cues.where(isHeard).length);
  }

  final usualTraces = traces(1);
  final usual = _Place.best(usualTraces, 1);
  var steady = usual;
  for (final rate in _otherRates) {
    final place = _Place.best(traces(rate), rate);
    // Another speed has to be clearly better: over a short while it looks like
    // the usual one.
    if (place.gain > math.max(usual.gain + _otherSpeedCost, steady.gain)) steady = place;
  }

  final cut = _findCuts(usualTraces);
  if (cut.length > 1 && _gainOf(cut) > steady.gain) {
    final pieces = <SubtitleFitPiece>[];
    for (final (i, place) in cut.indexed) {
      final shift = _fine(heard, cues, place);
      final from = i == 0 ? 0.0 : _whereItChanges(cues, heard, place, pieces.last, shift);
      pieces.add(SubtitleFitPiece(from: from, shift: shift));
    }
    return match(pieces, cut.map((place) => place.sureness).reduce(math.min));
  }
  return match([SubtitleFitPiece(from: 0, shift: _fine(heard, cues, steady), rate: steady.rate)], steady.sureness);
}

const double _otherSpeedCost = 4;

/// How much a part of the film has to stand out to have a delay of its own.
const double _enoughForPart = 4;
const double _cutCost = 9;

/// About half a minute each: short enough to tell where a delay changes.
Iterable<(int, int)> _blocks(VoiceStretch stretch) sync* {
  final count = math.max((stretch.seconds / 30).round(), 1);
  for (var i = 0; i < count; i++) {
    yield (stretch.length * i ~/ count, stretch.length * (i + 1) ~/ count);
  }
}

/// What half a minute says about every lag.
class _Trace {
  _Trace(this.from, this.to, this.products, this.voice, this.lines);

  /// In seconds of the film.
  final double from;
  final double to;

  /// For each lag from -[_lags] to [_lags], how well the voices go with the
  /// lines moved by it, not yet divided by how much of both there is.
  final Float64List products;
  final double voice;
  final Float64List lines;

  double gain(int i) => _gain(products[i], lines[i]);
}

/// How much more likely it is that these lines belong to what was heard than
/// that they don't, as a logarithm, so that it adds up over the film.
///
/// While a line is shown the curve of the voices, which spreads by one, is
/// about one higher. Sound next to itself says little new: 1.2 seconds count
/// as one look.
double _gain(double product, double lines) => voiceStep / 1.2 / 0.75 * (product - lines / 2);

class _Correlator {
  _Correlator(this.length) : _fourier = Fourier(Fourier.sizeFor(length + 2 * _lags));

  final int length;
  final Fourier _fourier;

  _Trace run(VoiceStretch stretch, int first, List<SubtitleCue> cues, double rate) {
    final size = _fourier.size, span = length + 2 * _lags;
    // The lines from as far before these voices to as far behind them as they
    // could be off.
    final shown = Float64List(span);
    final start = stretch.start + first * voiceStep;
    final origin = start - _lags * voiceStep;
    for (final cue in cues) {
      final from = ((cue.start * rate - origin) / voiceStep).round();
      final to = ((cue.end * rate - origin) / voiceStep).round();
      if (to <= 0 || from >= span) continue;
      shown.fillRange(math.max(from, 0), math.min(math.max(to, from + 1), span), 1);
    }
    final lines = withoutSlowChanges(shown);

    final re = Float64List(size)..setAll(0, lines);
    final im = Float64List(size);
    var voice = 0.0;
    for (var i = 0; i < length; i++) {
      final value = im[i] = stretch.coarse[first + i];
      voice += value * value;
    }
    _fourier.forward(re, im);
    final outRe = Float64List(size), outIm = Float64List(size);
    for (var k = 0; k < size; k++) {
      final o = (size - k) & (size - 1);
      final ar = (re[k] + re[o]) / 2, ai = (im[k] - im[o]) / 2;
      final br = (im[k] + im[o]) / 2, bi = (re[o] - re[k]) / 2;
      outRe[k] = ar * br + ai * bi;
      outIm[k] = ai * br - ar * bi;
    }
    _fourier.back(outRe, outIm);

    final power = Float64List(span + 1);
    for (var i = 0; i < span; i++) {
      power[i + 1] = power[i] + lines[i] * lines[i];
    }
    final products = Float64List(2 * _lags + 1), strength = Float64List(2 * _lags + 1);
    for (var j = 0; j <= 2 * _lags; j++) {
      products[2 * _lags - j] = outRe[j] / size;
      strength[2 * _lags - j] = power[j + length] - power[j];
    }
    return _Trace(start, start + length * voiceStep, products, voice, strength);
  }
}

/// The best spot for the lines of a part of the film.
class _Place {
  _Place(this.lag, this.rate, this.gain, this.sureness, this.from, this.to);

  static _Place best(List<_Trace> traces, double rate) {
    final count = 2 * _lags + 1;
    final likeness = Float64List(count);
    var voice = 0.0, seconds = 0.0;
    for (final trace in traces) {
      voice += trace.voice;
      seconds += trace.to - trace.from;
    }
    // A spot with hardly a line must not win by being empty.
    final fewest = 0.06 * seconds / voiceStep;
    var at = 0;
    var squares = 0.0, gain = 0.0;
    for (var i = 0; i < count; i++) {
      var product = 0.0, lines = 0.0;
      for (final trace in traces) {
        product += trace.products[i];
        lines += trace.lines[i];
      }
      likeness[i] = product * product.abs() / (voice * math.max(lines, fewest) + 1e-9);
      squares += likeness[i] * likeness[i];
      if (i == 0 || likeness[i] > likeness[at]) {
        at = i;
        gain = _gain(product, lines);
      }
    }
    final beside = (1.5 / voiceStep).round();
    var second = -1.0;
    for (var i = 0; i < count; i++) {
      if ((i - at).abs() > beside && likeness[i] > second) second = likeness[i];
    }
    return _Place(
      at - _lags,
      rate,
      gain,
      (likeness[at] - second) / (math.sqrt(squares / count) + 1e-6),
      traces.first.from,
      traces.last.to,
    );
  }

  final int lag;
  final double rate;
  final double gain;
  final double sureness;
  final double from;
  final double to;
}

double _gainOf(List<_Place> places) =>
    places.fold(0.0, (sum, place) => sum + place.gain) - _cutCost * (places.length - 1);

/// The likeliest way for the lag to change along the film: one place when it
/// does not.
List<_Place> _findCuts(List<_Trace> traces) {
  final count = 2 * _lags + 1;
  final slack = (0.25 / voiceStep).round();
  var best = Float64List(count);
  final origins = <Int32List>[];
  for (final (i, trace) in traces.indexed) {
    final gains = Float64List(count);
    for (var lag = 0; lag < count; lag++) {
      gains[lag] = trace.gain(lag);
    }
    final near = _highestAround(gains, slack);
    final next = Float64List(count), origin = Int32List(count);
    var top = 0;
    for (var lag = 1; lag < count; lag++) {
      if (best[lag] > best[top]) top = lag;
    }
    for (var lag = 0; lag < count; lag++) {
      final changes = i > 0 && best[top] - _cutCost > best[lag];
      origin[lag] = changes ? top : lag;
      next[lag] = near[lag] + (changes ? best[top] - _cutCost : best[lag]);
    }
    origins.add(origin);
    best = next;
  }
  var lag = 0;
  for (var i = 1; i < count; i++) {
    if (best[i] > best[lag]) lag = i;
  }
  final cuts = <int>[];
  for (var i = traces.length - 1; i > 0; i--) {
    final before = origins[i][lag];
    if (before != lag) cuts.insert(0, i);
    lag = before;
  }
  List<_Place> places() => [
    for (final (i, end) in [...cuts, traces.length].indexed)
      _Place.best(traces.sublist(i == 0 ? 0 : cuts[i - 1], end), 1),
  ];
  // A part that says little on its own goes with the one before or behind it,
  // whichever it takes less from.
  var found = places();
  while (found.length > 1) {
    final weakest = minBy(found.indexed, (place) => place.$2.sureness)!.$1;
    if (found[weakest].sureness >= _enoughForPart) break;
    final ways = [
      for (final cut in [if (weakest > 0) weakest - 1, if (weakest < cuts.length) weakest])
        (
          cut,
          _Place.best(traces.sublist(cut == 0 ? 0 : cuts[cut - 1], cut + 1 < cuts.length ? cuts[cut + 1] : null), 1),
        ),
    ];
    cuts.removeAt(maxBy(ways, (way) => way.$2.gain - found[way.$1].gain - found[way.$1 + 1].gain)!.$1);
    found = places();
  }
  return found;
}

Float64List _highestAround(Float64List values, int side) {
  final highest = Float64List.fromList(values);
  for (var i = 0; i < values.length; i++) {
    for (var j = math.max(i - side, 0); j <= math.min(i + side, values.length - 1); j++) {
      if (values[j] > highest[i]) highest[i] = values[j];
    }
  }
  return highest;
}

/// The exact shift around [place]: where the voices set in as the lines do.
///
/// Lines stay for a while after the last word, so the best overlap alone would
/// bring them too early.
double _fine(List<VoiceStretch> stretches, List<SubtitleCue> cues, _Place place) {
  final side = (0.4 / voiceStep).round(), around = (1 / voiceStep).round();
  final rises = Float64List(2 * around + 1);
  final rough = place.lag * voiceStep;
  var count = 0;
  for (final stretch in stretches) {
    final sums = Float64List(stretch.length + 1);
    var squares = 0.0;
    for (var i = 0; i < stretch.length; i++) {
      sums[i + 1] = sums[i] + stretch.fine[i];
      squares += stretch.fine[i] * stretch.fine[i];
    }
    final scale = math.sqrt(squares / stretch.length) + 1e-9;
    var before = double.negativeInfinity;
    for (final cue in cues) {
      final quiet = cue.start - before;
      before = cue.end;
      if (quiet < 0.25) continue;
      // A value stands for the middle of its sound, a step behind its start.
      final shown = cue.start * place.rate + rough;
      if (shown < place.from || shown > place.to) continue;
      final at = ((shown - stretch.start) / voiceStep - 1).round();
      if (at - around - side < 0 || at + around + side > stretch.length) continue;
      for (var i = -around; i <= around; i++) {
        final here = at + i;
        rises[i + around] += (sums[here + side] - 2 * sums[here] + sums[here - side]) / scale;
      }
      count++;
    }
  }
  if (count < 8) return rough + 0.3;
  final smooth = runningMean(rises, 3);
  var top = 0;
  for (var i = 1; i < smooth.length; i++) {
    if (smooth[i] > smooth[top]) top = i;
  }
  return rough + (top - around) * voiceStep;
}

/// Where around the start of [place] the lines stop going with the voices as
/// [last] has them, and start to with the shift [after].
double _whereItChanges(
  List<SubtitleCue> cues,
  List<VoiceStretch> stretches,
  _Place place,
  SubtitleFitPiece last,
  double after,
) {
  final before = last.shift;
  // The half minutes only tell roughly where: one full of noise misleads.
  final from = math.max(place.from - 240, last.from), to = math.min(place.from + 240, place.to);

  // How likely a line belongs there, for two things: voices while it is shown,
  // and voices that set in when it does. What each counts for comes from the
  // films this was tried on.
  double heard(SubtitleCue cue, double shift) {
    final middle = (cue.start + cue.end) / 2 + shift;
    for (final stretch in stretches) {
      if (middle < stretch.start || middle >= stretch.end) continue;
      int at(double time) => ((time + shift - stretch.start) / voiceStep).round().clamp(0, stretch.length);
      var during = 0.0, rise = 0.0;
      for (var i = at(cue.start); i < at(cue.end); i++) {
        during += stretch.coarse[i];
      }
      final start = at(cue.start) - 1, side = (0.4 / voiceStep).round();
      if (start >= side && start + side <= stretch.length) {
        for (var i = 0; i < side; i++) {
          rise += stretch.fine[start + i] - stretch.fine[start - 1 - i];
        }
      }
      return 0.4 * during * voiceStep + 0.7 * rise / side;
    }
    return 0;
  }

  final near = [
    for (final cue in cues)
      if (cue.end + math.max(before, after) > from && cue.start + math.min(before, after) < to) cue,
  ];
  if (near.isEmpty) return place.from;
  // For every line that could be the first one behind the change: what was
  // heard during the lines until then, and during those from there on.
  var score = near.fold(0.0, (sum, cue) => sum + heard(cue, after));
  var best = score, widest = 0.0, first = 0;
  for (var i = 1; i <= near.length; i++) {
    score += heard(near[i - 1], before) - heard(near[i - 1], after);
    final gap = i < near.length ? near[i].start - near[i - 1].end : 0.0;
    // Where nothing was heard the longest silence is the likeliest place.
    if (score > best + 1e-9 || (score > best - 1e-9 && gap > widest)) {
      best = math.max(best, score);
      widest = gap;
      first = i;
    }
  }
  if (first == 0) return near.first.start + math.min(before, after);
  if (first == near.length) return near.last.end + math.max(before, after);
  // In the silence between the two lines, as both are shown.
  return (near[first - 1].end + before + near[first].start + after) / 2;
}
