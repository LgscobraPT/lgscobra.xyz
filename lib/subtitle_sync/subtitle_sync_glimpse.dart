import 'dart:math' as math;

import 'subtitle_cues.dart';
import 'subtitle_fit.dart';
import 'voice_stretch.dart';

/// A few seconds of the film that show what was done: how loud the voices are
/// there, and where the lines stood and stand.
final class SubtitleSyncGlimpse {
  const SubtitleSyncGlimpse({required this.voices, required this.lines, required this.moved});

  static const int bars = 44;
  static const double _seconds = 22;

  /// The part of [stretch] with the most lines, or null without any.
  static SubtitleSyncGlimpse? of(
    List<SubtitleCue> cues,
    VoiceStretch stretch,
    SubtitleFit fit, {
    required double moved,
  }) {
    if (stretch.seconds < _seconds) return null;
    final shown = [
      for (final cue in cues) (start: fit.shownAt(cue.start), end: fit.shownAt(cue.end)),
    ].where((cue) => cue.end > stretch.start && cue.start < stretch.end).toList(growable: false);
    var from = stretch.start, most = 0;
    for (var start = stretch.start; start + _seconds <= stretch.end; start += 2) {
      final inside = shown.where((cue) => cue.start >= start && cue.end <= start + _seconds).length;
      if (inside > most) (from, most) = (start, inside);
    }
    if (most == 0) return null;

    final levels = <double>[];
    final first = (from - stretch.start) / voiceStep, each = _seconds / bars / voiceStep;
    for (var bar = 0; bar < bars; bar++) {
      final a = (first + bar * each).floor(), b = math.min((first + (bar + 1) * each).floor(), stretch.length);
      var sum = 0.0;
      for (var i = a; i < b; i++) {
        sum += stretch.coarse[i];
      }
      levels.add(b > a ? sum / (b - a) : 0);
    }
    final low = levels.reduce(math.min), high = levels.reduce(math.max);
    return SubtitleSyncGlimpse(
      voices: [for (final level in levels) high > low ? (level - low) / (high - low) : 0.5],
      lines: [
        for (final cue in shown)
          if (cue.end > from && cue.start < from + _seconds)
            (from: math.max((cue.start - from) / _seconds, 0), to: math.min((cue.end - from) / _seconds, 1)),
      ],
      moved: moved / _seconds,
    );
  }

  /// From 0 to 1, evenly spread over the width.
  final List<double> voices;

  /// Where the lines stand now, in parts of the width.
  final List<({double from, double to})> lines;

  /// How far they came, in widths, to the right when above zero.
  final double moved;
}
